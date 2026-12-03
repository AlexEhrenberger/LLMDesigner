import Foundation

/// What can go wrong talking to a mail server. The texts are German and never contain a password or token: the
/// server's own words are passed on, shortened, and servers don't repeat a login back.
enum MailError: LocalizedError, Equatable {
    case connection(host: String, reason: String)
    case closed(host: String)
    case timeout(host: String)
    case authentication(host: String, reply: String)
    case refused(host: String, reply: String)
    case unexpected(host: String, reply: String)
    case unusableCredential(String)
    case noCredential(String)

    var errorDescription: String? {
        switch self {
        case .connection(let host, let reason): "Keine Verbindung zu \(host): \(reason)"
        case .closed(let host): "\(host) hat die Verbindung beendet."
        case .timeout(let host): "\(host) antwortet nicht."
        case .authentication(let host, let reply): "\(host) hat die Anmeldung abgelehnt: \(reply)"
        case .refused(let host, let reply): "\(host) lehnt ab: \(reply)"
        case .unexpected(let host, let reply): "Unerwartete Antwort von \(host): \(reply)"
        case .unusableCredential(let message), .noCredential(let message): message
        }
    }

    /// A server's reply as it may appear in a message: one line, short.
    static func shortened(_ reply: String) -> String {
        let line = reply.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.count > 240 ? String(line.prefix(240)) + " …" : line
    }
}

/// A byte stream to a mail server. In the app it is a TLS connection (`StreamTaskTransport`); tests put a scripted
/// server in its place, so no test reaches the network.
protocol MailTransport: AnyObject, Sendable {
    /// Some bytes, at least one; throws when the other side has closed.
    func receive() async throws -> Data
    func send(_ data: Data) async throws
    /// Switches the open connection to TLS (STARTTLS); everything after this goes encrypted.
    func startTLS() async throws
    func close()
}

typealias MailTransportFactory = @Sendable (MailEndpoint) async throws -> MailTransport

/// TCP with TLS through `URLSessionStreamTask`, the one system API that can turn an open connection into a TLS one
/// (STARTTLS, which iCloud and Outlook need for SMTP); Network.framework can't. Certificates are checked against the
/// host name by the system. The connection goes out from this Mac; nothing here listens.
final class StreamTaskTransport: MailTransport, @unchecked Sendable {
    static let timeout: TimeInterval = 60

    private let session: URLSession
    private let task: URLSessionStreamTask
    private let host: String

    init(_ endpoint: MailEndpoint) {
        host = endpoint.host
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.timeout
        session = URLSession(configuration: configuration)
        task = session.streamTask(withHostName: endpoint.host, port: endpoint.port)
        task.resume()
        if endpoint.security == .tls { task.startSecureConnection() }
    }

    static let open: MailTransportFactory = { endpoint in StreamTaskTransport(endpoint) }

    func receive() async throws -> Data {
        let host = host
        return try await withCheckedThrowingContinuation { continuation in
            task.readData(ofMinLength: 1, maxLength: 256 * 1024, timeout: Self.timeout) { data, atEOF, error in
                if let error = error as? URLError {
                    continuation.resume(throwing: error.code == .timedOut ? MailError.timeout(host: host) : MailError.connection(host: host, reason: error.localizedDescription))
                } else if let error {
                    continuation.resume(throwing: MailError.connection(host: host, reason: error.localizedDescription))
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: atEOF ? MailError.closed(host: host) : MailError.timeout(host: host))
                }
            }
        }
    }

    func send(_ data: Data) async throws {
        let host = host
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            task.write(data, timeout: Self.timeout) { error in
                if let error {
                    continuation.resume(throwing: MailError.connection(host: host, reason: error.localizedDescription))
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func startTLS() async throws {
        task.startSecureConnection()
    }

    func close() {
        task.cancel()
        session.invalidateAndCancel()
    }
}

/// Lines and counted bytes over a transport. One conversation at a time; IMAP and SMTP both speak in CR LF lines,
/// IMAP adds byte counts for literals (the mails themselves).
final class MailConnection {
    /// Longer lines than this aren't mail protocol any more.
    static let maxLine = 8 * 1024 * 1024
    let transport: MailTransport
    let host: String
    private var buffer: [UInt8] = []
    private var start = 0

    init(_ transport: MailTransport, host: String) {
        self.transport = transport
        self.host = host
    }

    private var available: Int { buffer.count - start }

    private func fill() async throws {
        let data = try await transport.receive()
        if start > 0, start == buffer.count {
            buffer.removeAll(keepingCapacity: true)
            start = 0
        } else if start > 64 * 1024 {
            buffer.removeFirst(start)
            start = 0
        }
        buffer.append(contentsOf: data)
    }

    /// The next line, without its CR LF.
    func readLine() async throws -> [UInt8] {
        // Counted from `start`: filling may move the bytes in the buffer.
        var scanned = 0
        while true {
            if let newline = buffer[(start + scanned)...].firstIndex(of: 0x0A) {
                var end = newline
                if end > start, buffer[end - 1] == 0x0D { end -= 1 }
                let line = Array(buffer[start..<end])
                start = newline + 1
                return line
            }
            scanned = available
            guard available < Self.maxLine else { throw MailError.unexpected(host: host, reply: "Zeile zu lang") }
            try await fill()
        }
    }

    func readLineText() async throws -> String {
        let line = try await readLine()
        return String(bytes: line, encoding: .utf8) ?? String(decoding: line, as: UTF8.self)
    }

    func readBytes(_ count: Int) async throws -> [UInt8] {
        while available < count { try await fill() }
        let bytes = Array(buffer[start..<(start + count)])
        start += count
        return bytes
    }

    func write(_ text: String) async throws {
        try await transport.send(Data(text.utf8))
    }

    func write(_ data: Data) async throws {
        try await transport.send(data)
    }

    func startTLS() async throws {
        // Nothing may be left over from before: bytes that came in plain can't be trusted after the switch.
        guard available == 0 else { throw MailError.unexpected(host: host, reply: "Daten vor STARTTLS") }
        try await transport.startTLS()
    }

    func close() {
        transport.close()
    }
}
