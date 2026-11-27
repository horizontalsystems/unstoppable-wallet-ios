/// A chain plugin's transaction, described without kit types. The generic list, info, rate and
/// spam code render it, so a plugin supplies no view code for an ordinary transfer or contract call.
/// Built by the plugin per record, on demand.
public struct TransactionSummary {
    public enum Kind {
        case send(value: AppValue, to: String, sentToSelf: Bool, memo: String?)
        case receive(value: AppValue, from: String, memo: String?)
        /// Any other transaction with the account's net movement per asset: none for a call that moved
        /// nothing, several for a swap or a wrap.
        case contractCall(contract: String, method: String?, incoming: [TransferEvent], outgoing: [TransferEvent])
    }

    public let kind: Kind
    /// What the account paid for the transaction; nil when someone else paid.
    public let fee: AppValue?
    /// The account signed it. Only then are its outgoing legs the account's own for the spam cache.
    public let signedByAccount: Bool
    /// It never reached the chain (expired before inclusion): the status row reads "not processed".
    public let notProcessed: Bool

    public init(kind: Kind, fee: AppValue?, signedByAccount: Bool, notProcessed: Bool) {
        self.kind = kind
        self.fee = fee
        self.signedByAccount = signedByAccount
        self.notProcessed = notProcessed
    }
}
