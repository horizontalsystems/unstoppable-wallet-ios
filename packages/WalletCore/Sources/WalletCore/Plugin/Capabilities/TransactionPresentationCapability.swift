import Foundation

/// An action the plugin offers on one of its transactions, shown as an option row of the transaction info screen.
public struct TransactionAction {
    public let title: String
    /// An icon of the asset catalog; nil shows the row without one.
    public let icon: String?
    /// Called on the main thread on a tap. It calls `onSent` once the action has sent a transaction (the screen then
    /// shows the sent toast) and throws when it cannot start (the screen shows the error's description).
    public let perform: @MainActor (_ onSent: @escaping () -> Void) throws -> Void

    public init(title: String, icon: String, perform: @escaping @MainActor (_ onSent: @escaping () -> Void) throws -> Void) {
        self.title = title
        self.icon = icon
        self.perform = perform
    }

    /// An action titled with the host's words; the host picks its icon.
    public init(title: ActionTitle, perform: @escaping @MainActor (_ onSent: @escaping () -> Void) throws -> Void) {
        self.title = title.localized
        icon = title.icon
        self.perform = perform
    }
}

/// Describes the plugin's transaction records for the generic list, info, rate and spam code.
public protocol TransactionPresentationCapability: BlockchainPlugin {
    /// nil when the record is not the plugin's. Pure and cheap; called on any thread.
    func summary(record: TransactionRecord) -> TransactionSummary?

    /// The actions the plugin offers on `record`, in display order. Asked only when the record's blockchain is
    /// `resendable` (its descriptor) and the account is not a watch account; a plugin checks any other condition
    /// itself (a viewing-key account, for one). `adapter` is the transactions adapter of the record's source. Called on
    /// the main thread.
    func transactionActions(record: TransactionRecord, adapter: ITransactionsAdapter?) -> [TransactionAction]
}

public extension TransactionPresentationCapability {
    func transactionActions(record _: TransactionRecord, adapter _: ITransactionsAdapter?) -> [TransactionAction] {
        []
    }
}
