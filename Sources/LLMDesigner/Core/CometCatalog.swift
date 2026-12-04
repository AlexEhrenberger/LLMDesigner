import Foundation

/// CometAPI's models for the picker. `/v1/models` (with the key) says which ids may be called: several hundred of
/// every kind, without details. The public catalog `/api/models` (no key) says what many of them are: maker, name,
/// kind, context and price. Offered are the models that answer in a chat; the default model is always there, first.
enum CometCatalog {
    /// One entry of `/v1/models`. `supported_endpoint_types` is New API's hint ("openai", "image-generation", …);
    /// not every server sends it.
    struct ListedModel: Decodable, Sendable {
        let id: String
        var supportedEndpointTypes: [String]?

        private enum CodingKeys: String, CodingKey {
            case id
            case supportedEndpointTypes = "supported_endpoint_types"
        }
    }

    /// One entry of the public catalog. Everything but the id may be missing, empty or of an unexpected type (the
    /// context length comes as "1M", "200k", "1,050,000" or null), so each field is read on its own.
    struct Entry: Decodable, Sendable {
        let id: String
        var name: String?
        var provider: String?
        var providerSort: Int?
        var modelSort: Int?
        var modelType: String?
        var features: [String]?
        var contextLength: Int?
        var price: ModelPrice?
        /// Ids of other versions that belong to this entry, each with its own price.
        var variants: [String: ModelPrice] = [:]

        // Spelled out instead of `convertFromSnakeCase`, which would also rewrite the ids that are keys of
        // `matched_models` ("mj_fast" → "mjFast").
        private enum CodingKeys: String, CodingKey {
            case id, name, provider, features, pricing, upcoming
            case providerSort = "provider_sort"
            case modelSort = "model_sort"
            case modelType = "model_type"
            case contextLength = "context_length"
            case matchedModels = "matched_models"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            name = (try? container.decode(String.self, forKey: .name)).map { $0.trimmingCharacters(in: .whitespaces) }
                .flatMap { $0.isEmpty ? nil : $0 }
            provider = try? container.decode(String.self, forKey: .provider)
            providerSort = try? container.decode(Int.self, forKey: .providerSort)
            modelSort = try? container.decode(Int.self, forKey: .modelSort)
            modelType = try? container.decode(String.self, forKey: .modelType)
            features = try? container.decode([String].self, forKey: .features)
            contextLength = (try? container.decode(Int.self, forKey: .contextLength))
                ?? (try? container.decode(String.self, forKey: .contextLength)).flatMap(CometCatalog.parseContext)
            // Models announced but not yet offered carry a placeholder ($75 per million and more), not a price.
            let upcoming = (try? container.decode(Bool.self, forKey: .upcoming)) ?? false
            price = upcoming ? nil : try? container.decode(ModelPrice.self, forKey: .pricing)
            variants = (try? container.decode([String: Lossy<ModelPrice>].self, forKey: .matchedModels))?
                .compactMapValues(\.value) ?? [:]
        }
    }

    /// The default model's name; the catalog doesn't list it.
    static let defaultTitle = "Qwen 3.5 27B"
    static let otherProviders = "Weitere"

    /// The chat models among the listed ids, described from the catalog: the default first, then by maker (the
    /// catalog's order of makers, unknown ones last) and within a maker the newest first.
    static func models(listed: [ListedModel], catalog: [Entry]) -> [LMModel] {
        var known: [String: (entry: Entry, price: ModelPrice?)] = [:]
        for entry in catalog {
            for (id, price) in entry.variants { known[id.lowercased()] = (entry, price) }
        }
        // The entry's own id wins over a variant of the same name elsewhere.
        for entry in catalog { known[entry.id.lowercased()] = (entry, entry.price) }
        var providerRank: [String: Int] = [:]
        for entry in catalog {
            guard let provider = entry.provider.map(displayProvider) else { continue }
            providerRank[provider] = max(providerRank[provider] ?? 0, entry.providerSort ?? 0)
        }

        let defaultID = LLMProvider.cometAPI.defaultModel ?? ""
        var seen: Set<String> = [defaultID]
        var models: [(model: LMModel, rank: Int, sort: Int)] = []
        for item in listed where seen.insert(item.id).inserted {
            let info = known[item.id.lowercased()]
            guard isChatModel(id: item.id, entry: info?.entry, endpointTypes: item.supportedEndpointTypes) else { continue }
            let provider = info?.entry.provider.map(displayProvider) ?? guessProvider(item.id)
            let model = makeModel(
                id: item.id,
                // A variant has its own id; the entry's name belongs to the main one.
                title: info.flatMap { $0.entry.id.caseInsensitiveCompare(item.id) == .orderedSame ? $0.entry.name : nil },
                provider: provider,
                vision: isVision(id: item.id, entry: info?.entry),
                context: info?.entry.contextLength,
                price: info?.price
            )
            let rank = provider == otherProviders ? -1 : providerRank[provider] ?? 0
            models.append((model, rank, info?.entry.modelSort ?? 0))
        }
        models.sort { a, b in
            if a.rank != b.rank { return a.rank > b.rank }
            let providers = (a.model.publisher ?? "").localizedStandardCompare(b.model.publisher ?? "")
            if providers != .orderedSame { return providers == .orderedAscending }
            if a.sort != b.sort { return a.sort > b.sort }
            return a.model.id.localizedStandardCompare(b.model.id) == .orderedAscending
        }

        let defaultInfo = known[defaultID]
        let defaultModel = makeModel(
            id: defaultID, title: defaultTitle, provider: "Qwen",
            vision: true, context: LMModel.cometContextLength, price: defaultInfo?.price
        )
        return [defaultModel] + models.map(\.model)
    }

    private static func makeModel(id: String, title: String?, provider: String, vision: Bool, context: Int?, price: ModelPrice?) -> LMModel {
        let context = context ?? LMModel.cometContextLength
        return LMModel(
            id: id, type: vision ? "vlm" : "llm", publisher: provider, state: "loaded",
            maxContextLength: context, loadedContextLength: context,
            // CometAPI doesn't say which models take tools; the app tries, as with other servers.
            capabilities: ["tool_use"], contextBudget: LMModel.cometContextBudget,
            title: title, price: price
        )
    }

    // MARK: - Telling chat models apart

    /// Words in ids of models that make pictures, video, sound or vectors instead of answering in a chat. They win over
    /// the catalog, which also files a speaking Gemini under "text".
    static let nonChatWords = [
        "image", "video", "tts", "whisper", "transcribe", "realtime", "audio", "speech", "embed", "rerank", "moderation",
        "dall-e", "sora", "veo", "kling", "suno", "midjourney", "mj_", "flux", "seedream", "seedance", "runway",
        "luma", "hailuo", "vidu", "pika", "ideogram", "recraft", "stable-diffusion", "stability", "sdxl", "imagen",
        "music", "lyria", "eleven_", "cogview", "kolors", "banana", "magnific", "wanx", "-t2v", "-i2v",
    ]

    static func isChatModel(id: String, entry: Entry?, endpointTypes: [String]?) -> Bool {
        let lowercased = id.lowercased()
        if nonChatWords.contains(where: lowercased.contains) { return false }
        if let entry {
            if let type = entry.modelType, !type.isEmpty { return type == "text" || type == "chat" }
            if let features = entry.features, !features.isEmpty {
                return features.contains("text-to-text") || features.contains("image-to-text")
            }
        }
        if let types = endpointTypes, !types.isEmpty {
            // Only answers in /v1/chat/completions count; a model of the Responses API alone doesn't.
            return types.contains { ["openai", "anthropic", "gemini"].contains($0) }
        }
        return true
    }

    /// Whether pictures may go along: the catalog says so; otherwise the families known to read them.
    static func isVision(id: String, entry: Entry?) -> Bool {
        if let features = entry?.features, !features.isEmpty { return features.contains("image-to-text") }
        let lowercased = id.lowercased()
        return ["vision", "-vl", "vl-", "qwen3.5", "gpt-4o", "gpt-4.1", "gpt-5", "gpt-6", "claude", "gemini"]
            .contains(where: lowercased.contains)
    }

    // MARK: - Makers

    /// The catalog's makers as the picker shows them.
    static func displayProvider(_ provider: String) -> String {
        switch provider {
        case "Aliyun": "Qwen"
        case "Bytedance": "ByteDance"
        case "": otherProviders
        default: provider
        }
    }

    /// The maker of an id the catalog doesn't know, from the usual beginnings of ids; spelled like the catalog.
    static func guessProvider(_ id: String) -> String {
        let lowercased = id.lowercased()
        let prefixes: [(String, [String])] = [
            ("Qwen", ["qwen", "qwq"]),
            ("OpenAI", ["gpt", "o1", "o3", "o4", "chatgpt", "codex"]),
            ("Anthropic", ["claude"]),
            ("Google", ["gemini", "gemma"]),
            ("DeepSeek", ["deepseek"]),
            ("xAI", ["grok"]),
            ("Moonshot AI", ["kimi", "moonshot"]),
            ("Z.AI", ["glm", "chatglm"]),
            ("ByteDance", ["doubao", "seed"]),
            ("MiniMax", ["minimax", "abab"]),
            ("Meta", ["llama", "meta-"]),
            ("Mistral", ["mistral", "mixtral", "codestral", "magistral", "devstral"]),
            ("Hunyuan", ["hunyuan"]),
            ("Xiaomi", ["mimo"]),
            ("Baidu", ["ernie"]),
        ]
        // Ids like "deepseek-ai/DeepSeek-V3" name the maker before the slash.
        let name = lowercased.split(separator: "/").last.map(String.init) ?? lowercased
        for (provider, starts) in prefixes where starts.contains(where: { name.hasPrefix($0) || lowercased.hasPrefix($0) }) {
            return provider
        }
        return otherProviders
    }

    /// "1048576", "1,050,000", "200K", "1.0M", "1,000k tokens" → tokens. K and M count in 1024s, so the picker shows
    /// "200K" again.
    static func parseContext(_ text: String) -> Int? {
        let cleaned = text.lowercased().replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "tokens", with: "")
            .trimmingCharacters(in: .whitespaces)
        var number = cleaned
        var factor = 1.0
        if number.hasSuffix("k") { factor = 1024; number.removeLast() }
        else if number.hasSuffix("m") { factor = 1024 * 1024; number.removeLast() }
        guard let value = Double(number.trimmingCharacters(in: .whitespaces)), value > 0 else { return nil }
        return Int(value * factor)
    }
}

/// What a model costs at CometAPI, as the public catalog says: US dollars per million tokens, or per request for
/// models billed by call. Models with tiered prices have neither.
struct ModelPrice: Hashable, Decodable, Sendable {
    var input: Double?
    var output: Double?
    var perRequest: Double?

    private enum CodingKeys: String, CodingKey {
        case input, output
        case perRequest = "per_request"
    }

    init(input: Double? = nil, output: Double? = nil, perRequest: Double? = nil) {
        self.input = input
        self.output = output
        self.perRequest = perRequest
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        input = try? container.decode(Double.self, forKey: .input)
        output = try? container.decode(Double.self, forKey: .output)
        perRequest = try? container.decode(Double.self, forKey: .perRequest)
    }

    /// "$0.30 / $1.20" (input / output per million tokens) or "$0.04 je Anfrage"; nil without a price.
    var label: String? {
        if let input, let output { return "\(Self.dollars(input)) / \(Self.dollars(output))" }
        if let perRequest, perRequest > 0 { return "\(Self.dollars(perRequest)) je Anfrage" }
        return nil
    }

    static func dollars(_ value: Double) -> String {
        // $75, $4.41, $0.30, $0.05, $0.075: whole dollars without cents, a third digit only where there is one.
        let digits = value == value.rounded() ? 0...0 : 2...3
        return "$" + value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "en_US")))
    }
}

/// A list entry that is left out instead of failing the whole list.
struct Lossy<Value: Decodable & Sendable>: Decodable, Sendable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

/// CometAPI's model list for a while: the app asks every few seconds whether its source is there, and the catalog is
/// half a megabyte. Keyed by address and key, so a new key lists anew.
actor CometModelCache {
    static let shared = CometModelCache()
    static let maxAge: TimeInterval = 15 * 60

    private var stored: (key: String, date: Date, models: [LMModel])?

    func models(for key: String, force: Bool, load: @Sendable () async throws -> [LMModel]) async throws -> [LMModel] {
        if !force, let stored, stored.key == key, Date().timeIntervalSince(stored.date) < Self.maxAge {
            return stored.models
        }
        let models = try await load()
        stored = (key, Date(), models)
        return models
    }
}
