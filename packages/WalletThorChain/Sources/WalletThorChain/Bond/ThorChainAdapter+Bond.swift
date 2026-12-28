import BigInt
import Foundation
import ThorChainKit
import WalletCore

extension ThorChainAdapter {
    /// How far back the account's own transactions are read for a pending bond or a whitelist request. Both matter for a
    /// day at most.
    private static let lookback = 200

    private var kit: ThorChainKit.Kit {
        thorChainKitWrapper.thorChainKit
    }

    var bonds: [ThorChainBond] {
        bonds(kit.bonds)
    }

    func bonds(_ bonds: [ThorChainKit.Bond]) -> [ThorChainBond] {
        guard bondingSupported else {
            return []
        }

        return bonds.map { ThorChainBond(nodeAddress: $0.nodeAddress, amount: runeAmount($0.amount), status: $0.status.walletStatus) }
    }

    /// nil when the address is not a node.
    func bondNode(address: String) async throws -> ThorChainNode? {
        guard let node = try await kit.fetchNode(address: ThorChainKit.Address(address, network: kit.network)) else {
            return nil
        }

        let own = kit.address.raw

        return ThorChainNode(
            address: node.address,
            status: node.status.walletStatus,
            operatorFeePercent: Decimal(node.operatorFeeBps) / 100,
            canBond: node.isBondProvider(own),
            takesBonds: node.status.canBond,
            returnsBonds: node.status.canUnbond,
            bonded: runeAmount(node.bondOf(own)),
            totalBond: runeAmount(node.totalBond),
            pendingReward: runeAmount(node.pendingReward(of: own))
        )
    }

    /// Reads the stored history: not for the main thread. True also when it cannot be read, as it may then hold one.
    func mayHaveUnsettledBond(nodeAddress: String) -> Bool {
        guard let transactions = try? kit.latestTransactions(limit: Self.lookback) else {
            return true
        }

        return ThorChainUnsettledBonds.exists(transactions: transactions, nodeAddress: nodeAddress, now: Date())
    }

    /// Reads the stored history: not for the main thread. Throws when it cannot be read: "none" is then not known.
    func sentWhitelistRequests() throws -> [SentWhitelistRequest] {
        guard bondingSupported else {
            return []
        }

        return try RunebondRequests.sent(transactions: kit.latestTransactions(limit: Self.lookback), walletAddress: kit.address.raw, decimals: kit.decimals)
    }

    /// Whether a request to the node may still be answered, see `WhitelistRequestRules`. `beforeSend`: what
    /// cannot be read does not throw. It counts as a waiting request, unless only RUNEBond's answer is missing and the wallet
    /// has sent nothing lately.
    func hasPendingWhitelistRequest(nodeAddress: String, runebond: RunebondProvider, refresh: Bool, beforeSend: Bool = false) async throws -> Bool {
        let address = kit.address.raw
        let check = beforeSend ? WhitelistRequestRules.mayBePending : WhitelistRequestRules.isPending

        return try await check(nodeAddress, Date(), sentWhitelistRequests) {
            try await runebond.whitelistRequests(address: address, sent: $0, refresh: refresh)
        }
    }

    private func runeAmount(_ units: BigUInt) -> Decimal {
        Decimal(bigUInt: units, decimals: kit.decimals) ?? 0
    }
}

extension ThorChainKit.NodeStatus {
    var walletStatus: ThorChainNodeStatus {
        switch self {
        case .active: return .active
        case .ready: return .ready
        case .standby: return .standby
        case .whitelisted: return .whitelisted
        case .disabled: return .disabled
        case .unknown: return .unknown
        }
    }
}
