import Foundation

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
        /// list shows in place of a token, `typeTitle` the title of the type's row on the info screen (nil: "Operation Type").
        case unsupported(type: String, chainTitle: String, memo: String?, typeTitle: String? = nil)
        /// A payment the account received from a sender the chain may not report (`from` nil, read as "from unknown").
        case incomingTransfer(value: AppValue, from: String?)
        /// A payment the account sent to a recipient the chain may not report (`to` nil). Rendered as most chains
        /// render a send: an NFT's name in place of its fiat value, the sent-to-self note in a section of its own.
        case outgoingTransfer(value: AppValue, to: String?, sentToSelf: Bool)
        /// A swap through `exchange`. A side is nil until the chain reports it, as while the swap is pending.
        case swap(exchange: String, valueIn: AppValue?, valueOut: AppValue?)
        /// A transaction the app does not classify, with what it moved to and from the account.
        case unknown(incoming: [Transfer], outgoing: [Transfer])
        /// The creation of an account with its starting balance `value`. `incoming`: the account itself was created,
        /// funded by `counterparty`; otherwise the account funded the creation of `counterparty`. `title` is the list's
        /// subtitle.
        case accountCreation(value: AppValue, counterparty: String, incoming: Bool, title: String, memo: String?)
        /// A trust line limit `value` the account set, rendered as "no cap" at the chain's unlimited value: `title` is
        /// the list's subtitle, `amountTitle` names the amount on the info screen.
        case trustLimit(value: AppValue, title: String, amountTitle: String, memo: String?)
        /// A swap the chain settled on the account itself, with no exchange to name: the info screen shows both sides
        /// and the price in one section.
        case settledSwap(valueIn: AppValue, valueOut: AppValue, memo: String?)
        /// Tokens minted to the account, rendered as a receipt from the zero address.
        case mint(value: AppValue)
        /// Tokens the account burned, rendered as a send to the zero address.
        case burn(value: AppValue)
        /// A swap through a router the chain names (`routerName`, else its shortened `routerAddress`): the info screen
        /// shows both sides, the router and the price in one section.
        case routedSwap(routerName: String?, routerAddress: String, valueIn: AppValue, valueOut: AppValue)
        /// The deployment of a contract implementing `interfaces`.
        case contractDeploy(interfaces: [String])
        /// A call of `contract`'s `operation` with `value` attached from the account.
        case valueCall(contract: String, value: AppValue, operation: String)
        /// A payment the account received, rendered as most chains render a receipt except that the memo and
        /// `extraFields` follow the amount in a section of their own. `from` nil reads as "from unknown", unless `to`
        /// (the address it arrived at, when the chain reports it) names the payment in the list; the info screen shows
        /// `to` under the amount.
        case paymentReceived(value: AppValue, from: String?, to: String?, memo: String?)
        /// A payment the account sent to `to` (nil when the chain does not report it), rendered as most chains render a
        /// send except that the sent-to-self note, the memo and `extraFields` follow the amount in a section of their own.
        case paymentSent(value: AppValue, to: String?, sentToSelf: Bool, memo: String?)
        /// An action of the chain the app shows by name only, with no amount: the list shows `title` in place of a
        /// token and `subtitle` under it, the info screen `title` next to the blockchain's icon.
        case chainAction(title: String, subtitle: String)
        /// A move of `value` between the account's own pools, such as Zcash shielding: the list shows the direction's
        /// glyph and texts and a neutral amount, the info screen the direction's title and icon, the amount with no
        /// recipient and the sent-to-self note.
        case shielding(value: AppValue, direction: ShieldingDirection, memo: String?)
        /// Coins the account bonded to a validator `node`, or took back from it: the list shows the direction's glyph
        /// and the plugin's `texts`, the info screen a title of its own and the node. The amount reads as a send's for a
        /// bond, whose `value` is negative, and as a receipt's for an unbond. `recipient` is set when the returned coins
        /// went to another address than the account's: the amount is then neutral.
        case bond(value: AppValue, direction: BondDirection, texts: BondTexts, node: String, recipient: String?, memo: String?)
    }

    /// The direction of a `Kind.bond` action.
    public enum BondDirection {
        case bond
        case unbond

        var iconName: String {
            switch self {
            case .bond: return "lock"
            case .unbond: return "unlock"
            }
        }
    }

    /// The plugin's words for a `Kind.bond` action, already localized.
    public struct BondTexts {
        /// The info screen's title of the action.
        public let title: String
        /// The list's subtitles once completed, while pending and once failed.
        public let completed: String
        public let pending: String
        public let failed: String

        public init(title: String, completed: String, pending: String, failed: String) {
            self.title = title
            self.completed = completed
            self.pending = pending
            self.failed = failed
        }
    }

    /// The direction of a `Kind.shielding` move.
    public enum ShieldingDirection {
        case shield
        case unshield
        case migrate

        /// The info screen's title of the move.
        var txTitle: String {
            switch self {
            case .shield: return "transactions.shield".localized
            case .unshield: return "transactions.unshield".localized
            case .migrate: return "transactions.migrate".localized
            }
        }

        var txSubtitle: String {
            switch self {
            case .shield, .unshield: return "transactions.transfer".localized
            case .migrate: return "transactions.migrate.to_ironwood".localized
            }
        }

        /// The info screen's icon of the move.
        var txIconName: String {
            switch self {
            case .shield: return "shield"
            case .unshield: return "shield_off"
            case .migrate: return "arrow_out"
            }
        }
    }

    /// The addresses the spam cache takes from a transaction, given by a plugin whose chain has its own rule.
    public struct SpamAddresses {
        /// The recipients of the account's own send; nil when the transaction is not one.
        public let outgoing: [String]?
        /// The counterparties, taken when `outgoing` gives no address.
        public let counterparties: [String]

        public init(outgoing: [String]?, counterparties: [String]) {
            self.outgoing = outgoing
            self.counterparties = counterparties
        }
    }

    /// One movement of an unclassified transaction; `address` is nil when the chain does not report the counterparty.
    public struct Transfer {
        public let address: String?
        public let value: AppValue

        public init(address: String?, value: AppValue) {
            self.address = address
            self.value = value
        }
    }

    /// A row of the info screen that no kind covers, such as a payment's destination tag.
    public struct Field {
        public let title: String
        public let value: String

        public init(title: String, value: String) {
            self.title = title
            self.value = value
        }

        /// A row titled with the host's words.
        public init(title: SendFieldTitle, value: String) {
            self.init(title: title.localized, value: value)
        }
    }

    public let kind: Kind
    /// The fee the info screen shows; nil for none.
    public let fee: AppValue?
    /// The account signed it. Only then are its outgoing legs the account's own for the spam cache. Not consulted when
    /// `spamAddresses` is set.
    public let signedByAccount: Bool
    /// It never reached the chain (expired before inclusion): the status row reads "not processed".
    public let notProcessed: Bool
    /// Shown on the info screen after the kind's own rows and before the memo.
    public let extraFields: [Field]
    /// Shown on the info screen after the memo, each with a copy button, such as a transaction's secret key.
    public let copyableFields: [Field]
    /// The other actions of a transaction that carries several: the list shows `kind` only, the info screen a section
    /// for `kind` and then one for each of these, in order.
    public let additionalKinds: [Kind]
    /// The spam cache's addresses when the chain's rule is not the one the kinds imply; nil for that rule.
    public let spamAddresses: SpamAddresses?
    /// The list row when it is not `kind`'s, as for a transaction of several actions; nil for `kind`'s.
    public let listKind: Kind?
    /// The positions in `[kind] + additionalKinds` of the actions the chain reports failed: the info screen ends the
    /// last section of each with a failed status row.
    public let failedActions: Set<Int>
    /// A memo the info screen shows in a section of its own after every action's sections; nil for none.
    public let memoSection: String?
    /// The info screen offers the raw transaction, as the first row of the section that holds `kind`'s memo and
    /// `extraFields`; the row reads it from the transactions adapter when opened.
    public let showsRawTransaction: Bool
    /// What a received payment arrived at, in the chain's words, such as the kind of the account's address: the list
    /// reads "to <this>" when the payment names no sender. Nil for the kind's own line.
    public let receivedAt: String?
    /// The hash of a transaction that spends the same funds as this one: the list marks the row as a double spend and
    /// the info screen links the two transactions, after the raw transaction row. Nil for none.
    public let conflictingHash: String?
    /// The info screen offers to speed up and to cancel the transaction, before its date and status. The rows need a
    /// `ResendUI` of the plugin and an account that can sign.
    public let showsResendOptions: Bool
    /// The list's subtitle of a completed `.outgoingTransfer`, already localized, for a payment the plugin names by
    /// its purpose; nil for the recipient's line.
    public let completedSubtitle: String?

    public init(
        kind: Kind, fee: AppValue?, signedByAccount: Bool, notProcessed: Bool, extraFields: [Field] = [], copyableFields: [Field] = [],
        additionalKinds: [Kind] = [], spamAddresses: SpamAddresses? = nil, listKind: Kind? = nil, failedActions: Set<Int> = [],
        memoSection: String? = nil, showsRawTransaction: Bool = false, receivedAt: String? = nil,
        conflictingHash: String? = nil, showsResendOptions: Bool = false, completedSubtitle: String? = nil
    ) {
        self.receivedAt = receivedAt
        self.conflictingHash = conflictingHash
        self.showsResendOptions = showsResendOptions
        self.completedSubtitle = completedSubtitle
        self.kind = kind
        self.fee = fee
        self.signedByAccount = signedByAccount
        self.notProcessed = notProcessed
        self.extraFields = extraFields
        self.copyableFields = copyableFields
        self.additionalKinds = additionalKinds
        self.spamAddresses = spamAddresses
        self.listKind = listKind
        self.failedActions = failedActions
        self.memoSection = memoSection
        self.showsRawTransaction = showsRawTransaction
    }
}

/// The kinds a plugin words with the host's vocabulary.
public extension TransactionSummary.Kind {
    /// `.unsupported` with the type named by the host.
    static func unsupported(typeValue: SendFieldValue, chainTitle: String, memo: String?, typeTitle: String? = nil) -> Self {
        .unsupported(type: typeValue.localized, chainTitle: chainTitle, memo: memo, typeTitle: typeTitle)
    }

    /// `.chainAction` with the subtitle named by the host.
    static func chainAction(title: String, subtitleValue: SendFieldValue) -> Self {
        .chainAction(title: title, subtitle: subtitleValue.localized)
    }
}
