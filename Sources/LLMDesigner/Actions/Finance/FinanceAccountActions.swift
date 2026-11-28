import Foundation
import LLMDProtocol

// Several accounts in FinanceStudio, one folder each: every other finance action works on the open account. Like all
// finance actions they sit under `finance.*`, so the firewall shuts them while a model outside this Mac is the source.

extension ActionRegistry {
    func registerFinanceAccountActions() {
        register(FinanceAccountsListAction.self)
        register(FinanceAccountsCreateAction.self)
        register(FinanceAccountsSelectAction.self)
    }
}

let financeAccountProperty: JSONSchema = .string("Konto (ID oder Name)")

extension AppModel {
    func actionFinanceAccount(_ reference: String) throws -> FinanceAccountEntry {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let accounts = financeAccounts.accounts
        if let id = UUID(uuidString: reference) {
            guard let account = financeAccounts.account(id) else { throw RPCError.notFound("Konto \(reference) gibt es nicht.") }
            return account
        }
        let found = accounts.filter { $0.name.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        if found.count == 1 { return found[0] }
        let partial = accounts.filter { $0.name.localizedCaseInsensitiveContains(reference) }
        if partial.count == 1 { return partial[0] }
        if found.count + partial.count > 1 { throw RPCError.invalidParams("„\(reference)“ passt auf mehrere Konten; bitte die ID angeben.") }
        throw RPCError.notFound("Kein Konto heißt „\(reference)“.")
    }
}

struct FinanceAccountsListAction: LLMDAction {
    struct Item: Encodable, Sendable {
        var id: String
        var name: String
        var bank: String?
        var open: Bool
    }
    struct Output: Encodable, Sendable {
        var accounts: [Item]
    }
    static let descriptor = ActionDescriptor(
        id: "finance.accounts.list", summary: "Listet die Konten im FinanceStudio; open ist das geöffnete, auf das sich die anderen finance-Actions beziehen (private Daten)",
        kind: .read, security: financeRead, output: .freeObject(), example: "llmd finance accounts list", groups: ["finance.core"]
    )
    static func run(_ args: NoArgs, context: ActionContext) async throws -> Output {
        let list = context.app.financeAccounts
        return Output(accounts: list.accounts.map { Item(id: $0.id.uuidString, name: $0.name, bank: $0.bank.isEmpty ? nil : $0.bank, open: $0.id == list.currentID) })
    }
}

struct FinanceAccountsCreateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var name: String
    }
    static let descriptor = ActionDescriptor(
        id: "finance.accounts.create", summary: "Legt ein weiteres Konto an (mit den Kategorien und Regeln des geöffneten) und öffnet es",
        kind: .write, security: .localWrite,
        input: .object(["name": .string("Name, z. B. Tagesgeld")], required: ["name"]), output: .freeObject(),
        example: "llmd finance accounts create --name Tagesgeld"
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw RPCError.invalidParams("Der Name fehlt.") }
        let app = context.app
        app.financeAccounts.materializeCurrent()
        let before = app.financeAccounts.currentID
        let made = try app.newFinanceAccount(name: name, open: context.channel == .ui)
        if context.channel != .ui { app.selectFinanceAccount(made.id) }
        context.undoGroup.add(UndoStep(label: "Konto anlegen", undo: { [weak app] in
            guard let app else { return }
            app.selectFinanceAccount(before)
            _ = try? app.financeAccounts.trash(made.id)
        }, redo: {}))
        return OKOutput(id: made.id.uuidString, message: made.name)
    }
}

struct FinanceAccountsSelectAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String
        var open: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "finance.accounts.select", summary: "Macht ein Konto zum geöffneten: Buchungen, Kategorien und Planung der anderen finance-Actions beziehen sich danach darauf",
        kind: .write, security: .localWrite,
        input: .object(["account": financeAccountProperty, "open": .boolean("Auch in der App zeigen")], required: ["account"]),
        output: .freeObject(), example: "llmd finance accounts select --account Tagesgeld"
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let account = try app.actionFinanceAccount(args.account)
        let before = app.financeAccounts.currentID
        if args.open == true { app.openFinanceStudio(account: account.id) } else { app.selectFinanceAccount(account.id) }
        context.undoGroup.add(UndoStep(label: "Konto wechseln", undo: { [weak app] in app?.selectFinanceAccount(before) },
                                       redo: { [weak app] in app?.selectFinanceAccount(account.id) }))
        return OKOutput(id: account.id.uuidString, message: account.name)
    }
}
