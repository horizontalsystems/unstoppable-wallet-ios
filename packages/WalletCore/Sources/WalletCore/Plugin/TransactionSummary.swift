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
        /// A trust line the account set to hold `issuer`'s asset: `value` is its limit, rendered as "no cap" at the
        /// chain's unlimited value. `title` names the operation on the info screen.
        case trustLine(value: AppValue, issuer: String, title: String, memo: String?)
        /// A transaction the app does not interpret: `type` is the chain's name for it, `chainTitle` the label the
        /// list shows in place of a token.
        case unsupported(type: String, chainTitle: String, memo: String?)
    }

    /// A row of the info screen that no kind covers, such as a payment's destination tag.
    public struct Field {
        public let title: String
        public let value: String

        public init(title: String, value: String) {
            self.title = title
            self.value = value
        }
    }

    public let kind: Kind
    /// What the account paid for the transaction; nil when someone else paid.
    public let fee: AppValue?
    /// The account signed it. Only then are its outgoing legs the account's own for the spam cache.
    public let signedByAccount: Bool
    /// It never reached the chain (expired before inclusion): the status row reads "not processed".
    public let notProcessed: Bool
    /// Shown on the info screen after the kind's own rows and before the memo.
    public let extraFields: [Field]

    public init(kind: Kind, fee: AppValue?, signedByAccount: Bool, notProcessed: Bool, extraFields: [Field] = []) {
        self.kind = kind
        self.fee = fee
        self.signedByAccount = signedByAccount
        self.notProcessed = notProcessed
        self.extraFields = extraFields
    }
}
