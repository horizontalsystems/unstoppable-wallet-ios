import Foundation

/// What a whitelist request costs and how long it lasts.
public struct RunebondConfig: Equatable, Sendable {
    /// Where every whitelist request is sent. RUNEBond publishes the address as fixed, so it is part of the app and never
    /// read from an answer: whoever could change an answer could otherwise name where the user's RUNE goes.
    static let address = "thor1xazgmh7sv0p393t9ntj6q9p52ahycc8jjlaap9"

    /// The most a request may cost. The cost does come from RUNEBond, which may raise its anti-spam minimum; this bounds
    /// what a wrong answer can take from the account.
    static let maxRequestAmount: Decimal = 1

    /// What RUNEBond publishes; used while its config cannot be reached.
    static let `default` = RunebondConfig(minAmount: Decimal(sign: .plus, exponent: -1, significand: 1), requestExpiryDays: 15)

    public let minAmount: Decimal
    public let requestExpiryDays: Int
}

/// A node its operator listed on RUNEBond as open to bond providers. The texts are the operator's own, cleaned for display.
public struct RunebondNode: Equatable, Sendable {
    public let nodeAddress: String
    /// nil when the operator gave the node no name.
    public let name: String?
    public let description: String?
    /// On RUNEBond's own hosts, as `profileUrl`.
    public let logoUrl: String?
    public let profileUrl: String?
    public let minBond: Decimal
    public let targetTotalBond: Decimal?
    public let feePercent: Decimal
}

/// A request to a node operator to add the account's address as a bond provider.
public struct WhitelistRequest: Equatable, Sendable {
    public let nodeAddress: String
    public let intendedBond: Decimal
    public let status: Status
    public let requestedAt: Date?
    public let expiresAt: Date?
    public let txId: String?

    public enum Status: Sendable {
        /// Waiting for the operator.
        case pending
        /// The operator added the address: the account can bond.
        case approved
        /// The account has RUNE bonded to the node.
        case bonded
        /// Expired, the node left the network, or the operator removed the address.
        case rejected
        /// A status this version does not know, or a rejection that does not name the address.
        case unknown
    }
}

/// A whitelist request found in the account's own transaction history.
struct SentWhitelistRequest: Equatable, Sendable {
    let nodeAddress: String
    let intendedBond: Decimal
    let txId: String
    let sentAt: Date
}

/// What the account's bonds have earned, after the operators' fees.
public struct RunebondRewards: Equatable, Sendable {
    public let total: Decimal
    public let byNode: [String: Decimal]
}

enum RunebondError: Error {
    case invalidResponse
    case untrustedConfig
    case rateLimited
}
