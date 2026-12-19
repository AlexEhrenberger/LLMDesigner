import Foundation

/// The little of SMTP (RFC 5321) the module needs to hand one message to the provider: greeting, EHLO, STARTTLS
/// where the port needs it, AUTH (PLAIN with an app password, XOAUTH2 with a Microsoft token), envelope, DATA.
final class SMTPClient {
    struct Reply {
        var code: Int
        var lines: [String]
        var text: String { lines.joined(separator: " ") }
    }

    let connection: MailConnection
    private var host: String { connection.host }

    init(_ connection: MailConnection) {
        self.connection = connection
    }

    /// "250-…" lines go on, "250 …" ends the reply.
    func reply() async throws -> Reply {
        var lines: [String] = []
        while true {
            let line = try await connection.readLineText()
            guard line.count >= 3, let code = Int(line.prefix(3)) else {
                throw MailError.unexpected(host: host, reply: MailError.shortened(line))
            }
            lines.append(String(line.dropFirst(4)))
            if line.count == 3 || line[line.index(line.startIndex, offsetBy: 3)] != "-" {
                return Reply(code: code, lines: lines)
            }
        }
    }

    @discardableResult
    private func expect(_ codes: Set<Int>, after command: String?, isLogin: Bool = false) async throws -> Reply {
        if let command { try await connection.write(command + "\r\n") }
        let reply = try await reply()
        guard codes.contains(reply.code) else {
            let text = MailError.shortened("\(reply.code) \(reply.text)")
            throw isLogin ? MailError.authentication(host: host, reply: text) : MailError.refused(host: host, reply: text)
        }
        return reply
    }

    /// The address literal says who speaks without giving away the Mac's name.
    static let helloName = "[127.0.0.1]"

    func open(security: MailEndpoint.Security) async throws {
        try await expect([220], after: nil)
        try await expect([250], after: "EHLO \(Self.helloName)")
        if security == .startTLS {
            try await expect([220], after: "STARTTLS")
            try await connection.startTLS()
            // What was said before TLS doesn't count any more.
            try await expect([250], after: "EHLO \(Self.helloName)")
        }
    }

    func authenticate(_ auth: MailAuth) async throws {
        switch auth {
        case .password(let user, let password):
            let payload = Data("\0\(user)\0\(password)".utf8).base64EncodedString()
            try await expect([235], after: "AUTH PLAIN \(payload)", isLogin: true)
        case .xoauth2(let user, let token):
            try await connection.write("AUTH XOAUTH2 \(MailAuth.xoauth2Payload(user: user, token: token))\r\n")
            var answer = try await reply()
            // A failed XOAUTH2 answers 334 with details; an empty line ends the exchange and brings the error.
            if answer.code == 334 {
                try await connection.write("\r\n")
                answer = try await reply()
            }
            guard answer.code == 235 else {
                throw MailError.authentication(host: host, reply: MailError.shortened("\(answer.code) \(answer.text)"))
            }
        }
    }

    func send(_ message: Data, from sender: String, to recipients: [String]) async throws {
        try await expect([250], after: "MAIL FROM:<\(sender)>")
        for recipient in recipients {
            try await expect([250, 251], after: "RCPT TO:<\(recipient)>")
        }
        try await expect([354], after: "DATA")
        try await connection.write(Self.dotStuffed(message))
        try await expect([250], after: nil)
    }

    func quit() async {
        _ = try? await expect([221], after: "QUIT")
    }

    /// CR LF line ends, a leading "." doubled, and the closing "." line.
    static func dotStuffed(_ message: Data) -> Data {
        let text = String(decoding: message, as: UTF8.self)
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var body = lines.map { $0.hasPrefix(".") ? "." + $0 : $0 }
        if body.last == "" { body.removeLast() }
        return Data((body.joined(separator: "\r\n") + "\r\n.\r\n").utf8)
    }

    /// Hands one message to the provider.
    static func deliver(_ message: Data, from sender: String, to recipients: [String], endpoint: MailEndpoint, auth: MailAuth,
                        transport factory: MailTransportFactory) async throws {
        let transport = try await factory(endpoint)
        let connection = MailConnection(transport, host: endpoint.host)
        defer { connection.close() }
        let smtp = SMTPClient(connection)
        try await smtp.open(security: endpoint.security)
        try await smtp.authenticate(auth)
        try await smtp.send(message, from: sender, to: recipients)
        await smtp.quit()
    }
}
