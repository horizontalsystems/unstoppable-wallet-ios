import Foundation
import MarketKit

/// How a blockchain's send form and swap deposits treat a memo.
public struct MemoPolicy {
    public let type: MemoType
    /// The send form's memo limit in UTF-8 bytes; nil when the form offers no memo.
    public let maxBytes: Int?
    public let ridesOpReturn: Bool

    public static let none = MemoPolicy(type: .none, maxBytes: nil, ridesOpReturn: false)

    public init(type: MemoType, maxBytes: Int?, ridesOpReturn: Bool) {
        self.type = type
        self.maxBytes = maxBytes
        self.ridesOpReturn = ridesOpReturn
    }
}

/// Static facts about one blockchain a plugin supports. Pure data: `BlockchainType` and `Token` members read
/// them, with a neutral answer for a chain no plugin describes.
public struct BlockchainDescriptor {
    /// Per-chain feature gates read by generic code.
    public struct Flags: OptionSet, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// Transactions come from one account-wide source rather than one per token.
        public static let singleTransactionSource = Flags(rawValue: 1 << 0)
        /// The transaction list can be filtered by a contact's address.
        public static let transactionContactFilter = Flags(rawValue: 1 << 1)
        /// Enter Address runs the phishing check.
        public static let phishingCheck = Flags(rawValue: 1 << 2)
        /// Private send cannot pay out on this chain.
        public static let privateSendUnsupported = Flags(rawValue: 1 << 4)
        /// The chain is privacy-native, so swap private send is not offered.
        public static let swapPrivateSendExcluded = Flags(rawValue: 1 << 5)
        /// A payment carries a destination tag (a field of the transaction) instead of a memo: the send form
        /// offers it and a swap deposit's attachment rides in it.
        public static let destinationTag = Flags(rawValue: 1 << 6)
        /// The app status screen lists the chain's adapter status.
        public static let appStatusVisible = Flags(rawValue: 1 << 7)
    }

    /// The `family` of every EVM chain; `BlockchainType.isEvm` tests for it.
    public static let evmFamily = "evm"
    /// The `family` of Bitcoin and the chains built like it: Bitcoin Cash, eCash, Litecoin and Dash.
    public static let bitcoinFamily = "bitcoin"

    public let type: BlockchainType
    public let family: String
    /// Position in blockchain lists; lower first.
    let order: Int
    let nativeTokenQueries: [TokenQuery]
    let defaultTokenQuery: TokenQuery
    let restoreSettingTypes: [RestoreSettingType]
    let memo: MemoPolicy
    let uriScheme: String?
    let feePriceScale: FeePriceScale
    let resendable: Bool
    let blockTime: TimeInterval?
    let description: String
    let sendToSelfAllowed: Bool
    /// Send to self for a non-native token of the chain.
    let tokenSendToSelfAllowed: Bool
    /// A payment URI's scheme is stripped from the address; false where the scheme is part of the canonical form.
    let removesUriScheme: Bool
    let flags: Flags
    /// The amount that stands for "no cap" in a token limit (a trust line's), shown as unlimited; nil when the
    /// chain uses the 256-bit maximum.
    let unlimitedTokenValue: Decimal?
    /// The query parameter of a payment URI that carries the amount (such as `tx_amount`); nil for the generic one
    /// (`value` on an EVM chain, `amount` elsewhere). It must be a field `AddressUri` knows.
    let uriAmountParameter: String?

    public init(type: BlockchainType, family: String) {
        self.init(type: type, family: family, order: .max)
    }

    public init(
        type: BlockchainType,
        family: String,
        order: Int = .max,
        nativeTokenQueries: [TokenQuery]? = nil,
        defaultTokenQuery: TokenQuery? = nil,
        restoreSettingTypes: [RestoreSettingType] = [],
        memo: MemoPolicy = .none,
        uriScheme: String? = nil,
        feePriceScale: FeePriceScale = .gwei,
        resendable: Bool = true,
        blockTime: TimeInterval? = nil,
        description: String = "",
        sendToSelfAllowed: Bool = true,
        tokenSendToSelfAllowed: Bool? = nil,
        removesUriScheme: Bool = false,
        flags: Flags = [],
        unlimitedTokenValue: Decimal? = nil,
        uriAmountParameter: String? = nil
    ) {
        let nativeTokenQuery = TokenQuery(blockchainType: type, tokenType: .native)

        self.type = type
        self.family = family
        self.order = order
        self.nativeTokenQueries = nativeTokenQueries ?? [nativeTokenQuery]
        self.defaultTokenQuery = defaultTokenQuery ?? nativeTokenQuery
        self.restoreSettingTypes = restoreSettingTypes
        self.memo = memo
        self.uriScheme = uriScheme
        self.feePriceScale = feePriceScale
        self.resendable = resendable
        self.blockTime = blockTime
        self.description = description
        self.sendToSelfAllowed = sendToSelfAllowed
        self.tokenSendToSelfAllowed = tokenSendToSelfAllowed ?? sendToSelfAllowed
        self.removesUriScheme = removesUriScheme
        self.flags = flags
        self.unlimitedTokenValue = unlimitedTokenValue
        self.uriAmountParameter = uriAmountParameter
    }
}
