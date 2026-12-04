import SwiftUI

/// The source (LM Studio, Kapitsa or CometAPI) and its models to choose from: what LM Studio has loaded (and the others
/// it offers), Kapitsa's one model, or CometAPI's chat models with search and prices. Opens from the connection row at
/// the bottom of the sidebar.
struct ModelPickerPanel: View {
    @Environment(AppModel.self) private var app
    let close: () -> Void
    @State private var showAvailable = false

    var body: some View {
        @Bindable var app = app

        VStack(alignment: .leading, spacing: 2) {
            Picker("Quelle", selection: $app.provider) {
                ForEach(LLMProvider.allCases) { provider in
                    Text(provider.label).tag(provider)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 6)

            if app.provider == .cometAPI, !app.loadedModels.isEmpty {
                CometModelList(close: close)
            } else {
                localModels
            }

            Divider().overlay(Theme.border).padding(.vertical, 6)
            HStack(spacing: 8) {
                StatusDot(color: app.connection.color, size: 6)
                Text(app.hostDescription)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button {
                    // Asks CometAPI anew instead of taking its list from the cache.
                    Task { await app.refreshModels(force: true) }
                } label: {
                    Label("Aktualisieren", systemImage: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
        .padding(8)
        .frame(width: app.provider == .cometAPI ? 420 : 380)
        .background(Theme.elevated)
        .onAppear {
            showAvailable = app.currentModel.map { !$0.isLoaded } ?? false
        }
    }

    @ViewBuilder private var localModels: some View {
        sectionLabel(app.provider == .kapitsa ? "In Kapitsa aktiv" : app.provider == .cometAPI ? "Bei CometAPI (Internet)" : "In LM Studio geladen")

        if app.loadedModels.isEmpty {
            Text(emptyText)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        } else {
            ForEach(app.loadedModels) { model in
                ModelRow(model: model, isSelected: model.id == app.currentModelId) {
                    app.selectModel(model.id)
                    close()
                }
            }
        }

        if !app.availableModels.isEmpty {
            Divider().overlay(Theme.border).padding(.vertical, 6)
            Button {
                withAnimation(.snappy(duration: 0.2)) { showAvailable.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text("Weitere Modelle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Tag(text: "\(app.availableModels.count)")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                        .rotationEffect(.degrees(showAvailable ? 90 : 0))
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showAvailable {
                Text("Nicht geladen. LM Studio lädt sie beim ersten Senden (Just-in-Time).")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(app.availableModels) { model in
                            ModelRow(model: model, isSelected: model.id == app.currentModelId) {
                                app.selectModel(model.id)
                                close()
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }

        if app.provider == .kapitsa, !app.loadedModels.isEmpty {
            Text("Kapitsa stellt das Modell bereit, mit dem es gestartet wurde (kapitsa serve --model …).")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.top, 4)
        }
    }

    private var emptyText: String {
        switch (app.provider, app.connection) {
        case (.kapitsa, .connected): "Kapitsa meldet kein aktives Modell."
        case (.kapitsa, _): "Keine Verbindung zu Kapitsa. Im Terminal starten mit „kapitsa serve --model 9b“."
        case (.lmStudio, .connected): "Aktuell ist kein Modell geladen. Lade eines in LM Studio oder wähle unten ein verfügbares Modell."
        case (.lmStudio, _): "Keine Verbindung zu LM Studio."
        case (.cometAPI, .connected): "CometAPI meldet keine Chat-Modelle."
        case (.cometAPI, _): "Keine Verbindung zu CometAPI. Prüfe den API-Schlüssel in den Einstellungen."
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 4)
    }
}

private struct ModelRow: View {
    let model: LMModel
    let isSelected: Bool
    /// CometAPI doesn't say which models take tools; there the tag would be on every row and say nothing.
    var showsTools = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: model.isVision ? "eye" : "cpu")
                    .font(.system(size: 13))
                    .foregroundStyle(model.isLoaded ? Theme.textPrimary : Theme.textTertiary)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.ink.opacity(0.05)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.displayName)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(model.isLoaded ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 4) {
                        if let quantization = model.quantization { Tag(text: quantization) }
                        if let format = model.compatibilityType { Tag(text: format.uppercased()) }
                        if model.isVision { Tag(text: "Vision", color: Theme.accent) }
                        if showsTools, model.supportsTools { Tag(text: "Tools") }
                        if let context = contextLabel { Tag(text: context) }
                        if let price = model.price?.label { Tag(text: price, color: Theme.textPrimary) }
                    }
                }
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(model.id)
    }

    private var contextLabel: String? {
        if let loaded = model.loadedContextLength { return "\(LMModel.formatTokens(loaded)) ctx" }
        if let max = model.maxContextLength { return "max \(LMModel.formatTokens(max))" }
        return nil
    }
}

/// CometAPI's chat models: the default always on top, then a search over name, id and maker, and the rest grouped by
/// maker with their prices.
private struct CometModelList: View {
    @Environment(AppModel.self) private var app
    let close: () -> Void
    @State private var query = ""

    var body: some View {
        let defaultID = LLMProvider.cometAPI.defaultModel
        let defaultModel = app.loadedModels.first { $0.id == defaultID }
        let others = filtered(app.loadedModels.filter { $0.id != defaultID })

        VStack(alignment: .leading, spacing: 2) {
            if let defaultModel {
                label("Standard")
                row(defaultModel)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                TextField("Modell oder Anbieter suchen", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
                Tag(text: "\(app.loadedModels.count - (defaultModel == nil ? 0 : 1))")
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.ink.opacity(0.05)))
            .padding(.horizontal, 6)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if others.isEmpty {
                            Text("Kein Modell passt zu „\(query)“.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                        ForEach(groups(others), id: \.provider) { group in
                            label(group.provider)
                            ForEach(group.models) { model in row(model).id(model.id) }
                        }
                    }
                }
                .frame(maxHeight: 360)
                .onAppear {
                    // The chosen model in view, if it isn't the default on top.
                    if let current = app.currentModelId, current != defaultID { proxy.scrollTo(current, anchor: .center) }
                }
            }

            Text("Preise laut CometAPI-Katalog in US-Dollar je 1 Mio. Tokens (Eingabe / Ausgabe); ohne Angabe nennt der Katalog keinen. Alles, was das Modell liest, geht ins Internet.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.top, 6)
        }
    }

    private func filtered(_ models: [LMModel]) -> [LMModel] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return models }
        return models.filter { model in
            let text = [model.id, model.title ?? "", model.publisher ?? ""].joined(separator: " ").lowercased()
            return words.allSatisfy(text.contains)
        }
    }

    /// Consecutive models of one maker; the list comes sorted by maker (`CometCatalog.models`).
    private func groups(_ models: [LMModel]) -> [(provider: String, models: [LMModel])] {
        var groups: [(provider: String, models: [LMModel])] = []
        for model in models {
            let provider = model.publisher ?? CometCatalog.otherProviders
            if groups.last?.provider == provider { groups[groups.count - 1].models.append(model) }
            else { groups.append((provider, [model])) }
        }
        return groups
    }

    private func row(_ model: LMModel) -> some View {
        ModelRow(model: model, isSelected: model.id == app.currentModelId, showsTools: false) {
            app.selectModel(model.id)
            close()
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}
