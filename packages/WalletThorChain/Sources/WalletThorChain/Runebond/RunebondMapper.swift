import BigInt
import Foundation
import ThorChainKit
import WalletCore

/// RUNEBond's answers turned into models; entries that do not parse are left out.
enum RunebondMapper {
    private static let runeDecimals = 8
    private static let maxBasisPoints = 10000
    private static let maxNameLength = 40
    private static let maxDescriptionLength = 600
    private static let host = "runebond.com"

    /// nil when the answer cannot be trusted with a payment: it names another address than the one RUNEBond is known by,
    /// or asks for more than a request may cost. The answer's address is only compared, never used.
    static func config(_ response: RunebondConfigResponse) -> RunebondConfig? {
        guard response.listingAddress == RunebondConfig.address,
              let minAmount = amount(response.listingMinAmount), minAmount > 0, minAmount <= RunebondConfig.maxRequestAmount
        else {
            return nil
        }

        let expiryDays = response.whitelistRequestExpiryDays.flatMap { $0 > 0 ? $0 : nil }

        return RunebondConfig(minAmount: minAmount, requestExpiryDays: expiryDays ?? RunebondConfig.default.requestExpiryDays)
    }

    /// In RUNEBond's order. nil when the answer has no list, or has entries of which none can be read: neither is an empty
    /// directory.
    static func nodes(_ response: RunebondListedNodesResponse) -> [RunebondNode]? {
        guard let entries = response.nodes else {
            return nil
        }

        var addresses = Set<String>()
        let nodes = entries.compactMap { $0.flatMap(node) }.filter { addresses.insert($0.nodeAddress).inserted }

        return nodes.isEmpty && !entries.isEmpty ? nil : nodes
    }

    private static func node(_ node: RunebondListedNodesResponse.Node) -> RunebondNode? {
        guard let nodeAddress = address(node.nodeAddress), let minBond = amount(node.minBond), let feeBps = node.feeBps, (0 ... maxBasisPoints).contains(feeBps) else {
            return nil
        }

        return RunebondNode(
            nodeAddress: nodeAddress,
            name: text(node.name, maxLength: maxNameLength, singleLine: true),
            description: text(node.description, maxLength: maxDescriptionLength, singleLine: false),
            logoUrl: runebondUrl(node.logoUrl),
            profileUrl: runebondUrl(node.profileUrl),
            minBond: minBond,
            targetTotalBond: amount(node.targetTotalBond).flatMap { $0 > 0 ? $0 : nil },
            feePercent: Decimal(feeBps) / 100
        )
    }

    /// Requests of `address` only. nil when the answer is about another address, or has no list of requests: neither is
    /// "no requests", which would let the user pay for one that is already waiting.
    static func requests(address: String, response: RunebondWhitelistRequestsResponse) -> [WhitelistRequest]? {
        guard response.address == address, let entries = response.requests else {
            return nil
        }

        let requests = entries.compactMap { $0.flatMap { request(address: address, request: $0) } }
        let namedNodes = Set(requests.filter(\.named).map(\.request.nodeAddress))

        // an entry that names no provider may be somebody else's: it must not outweigh one that names this address,
        // unless it is waiting, as leaving that out could let the user pay again
        return requests.filter { $0.named || $0.request.status == .pending || !namedNodes.contains($0.request.nodeAddress) }.map(\.request)
    }

    /// The answer is about `address`, so an entry that names no provider is its request too: left out, it could be paid for
    /// again. One that names another provider is not. `named`: the entry names `address`.
    private static func request(address: String, request: RunebondWhitelistRequestsResponse.Request) -> (request: WhitelistRequest, named: Bool)? {
        let providerAddress = request.providerAddress ?? ""

        guard providerAddress.isEmpty || providerAddress == address, let nodeAddress = self.address(request.nodeAddress) else {
            return nil
        }

        let status: WhitelistRequest.Status

        switch request.status {
        case "pending": status = .pending
        case "approved": status = .approved
        case "bonded": status = .bonded
        // a rejection lets the user pay again, so it counts only when it names this address
        case "rejected": status = providerAddress.isEmpty ? .unknown : .rejected
        default: status = .unknown
        }

        let whitelistRequest = WhitelistRequest(
            nodeAddress: nodeAddress,
            intendedBond: amount(request.intendedBond) ?? 0,
            status: status,
            requestedAt: time(request.requestedAt),
            expiresAt: time(request.expiresAt),
            txId: request.txId.flatMap { $0.isEmpty ? nil : $0 }
        )

        return (whitelistRequest, !providerAddress.isEmpty)
    }

    static func rewards(address: String, total: RunebondRewardsResponse, byNode: RunebondRewardsByNodeResponse) -> RunebondRewards? {
        guard total.address == address, byNode.address == address, let paid = amount(total.totals?.totalPaid) else {
            return nil
        }

        var amounts = [String: Decimal]()

        for case let node? in byNode.nodes ?? [] {
            if let nodeAddress = self.address(node.nodeAddress), let paid = amount(node.totalPaid) {
                amounts[nodeAddress] = paid
            }
        }

        return RunebondRewards(total: paid, byNode: amounts)
    }

    /// A THORChain address checked in full and returned in the one form the chain writes it in; nil for anything else.
    static func address(_ value: String?) -> String? {
        value.flatMap { try? ThorChainKit.Address($0, network: .mainnet).raw }
    }

    /// Base units: digits only, and no more of them than a `Decimal` holds.
    static func units(_ value: String?) -> BigUInt? {
        guard let value, !value.isEmpty, value.utf8.count <= 38, value.utf8.allSatisfy({ (48 ... 57).contains($0) }) else {
            return nil
        }

        return BigUInt(value)
    }

    private static func amount(_ value: String?) -> Decimal? {
        units(value).flatMap { Decimal(bigUInt: $0, decimals: runeDecimals) }
    }

    /// The operator writes the name and the description. The name titles a row the user taps to bond, so it is one short
    /// line. The description keeps its paragraphs, but no control or invisible formatting characters, which can reorder
    /// what is read, and no length that buries the app's own notes under it.
    private static func text(_ value: String?, maxLength: Int, singleLine: Bool) -> String? {
        guard let value else {
            return nil
        }

        let cleaned = singleLine
            ? value.replacingOccurrences(of: "[\\s\\p{Cc}\\p{Cf}]+", with: " ", options: .regularExpression)
            : value.replacingOccurrences(of: "[[\\p{Cc}\\p{Cf}]&&[^\\n]]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)

        // counted in scalars: one character can carry any number of combining marks
        let cut = String(String.UnicodeScalarView(cleaned.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(maxLength)))
        let result = cut.trimmingCharacters(in: .whitespacesAndNewlines)

        return result.isEmpty ? nil : result
    }

    /// Logos are loaded, and the profile opened, without asking: from RUNEBond's own hosts only, so a listing cannot point
    /// the app at an address of the operator's choosing.
    private static func runebondUrl(_ value: String?) -> String? {
        guard let value, let url = URL(string: value, encodingInvalidCharacters: false),
              url.scheme == "https", url.user == nil, url.password == nil,
              let urlHost = url.host?.lowercased(), urlHost == host || urlHost.hasSuffix(".\(host)")
        else {
            return nil
        }

        return value
    }

    /// nil for a time that cannot be read: it leaves that one time unknown and does not fail the list it is in.
    private static func time(_ value: String?) -> Date? {
        guard let value else {
            return nil
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        if let date = formatter.date(from: value) {
            return date
        }

        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}
