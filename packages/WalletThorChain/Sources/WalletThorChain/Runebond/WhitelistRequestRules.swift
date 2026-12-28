import Foundation
import WalletCore

/// What stands in the way of a whitelist request, and what the user should know before sending one. A request is a paid
/// transaction; nothing on-chain rejects a pointless one, so these checks alone stop the user from paying for it.
public enum WhitelistRequestRules {
    /// `amount` is the bond the user intends to make, `cost` what the request itself takes: RUNEBond's minimum plus the fee.
    public static func error(amount: Decimal?, minBond: Decimal, spendable: Decimal, cost: Decimal, whitelisted: Bool, pending: Bool, decimals: Int) -> WhitelistRequestError? {
        if whitelisted {
            return .alreadyWhitelisted
        }

        if pending {
            return .requestPending
        }

        if spendable < cost {
            return .insufficientBalance
        }

        // the memo carries the amount in base units; the operator must read what the user typed
        if ThorChainBondAmounts.isTooPrecise(amount, decimals: decimals) {
            return .tooPrecise
        }

        if let amount, amount > 0, amount < minBond {
            return .belowMinimum
        }

        return nil
    }

    /// True when the account could not make the bond after paying for the request. The request is still allowed: the RUNE
    /// may arrive while the operator decides.
    public static func exceedsBalance(amount: Decimal?, spendable: Decimal, cost: Decimal) -> Bool {
        amount.map { $0 > max(spendable - cost, 0) } ?? false
    }

    /// nil when `amount` is not a positive whole number of base units.
    static func memo(amount: Decimal?, nodeAddress: String, providerAddress: String, decimals: Int) -> String? {
        amount
            .flatMap { try? ThorChainBondAmounts.baseUnits($0, decimals: decimals) }
            .flatMap { RunebondMemo.whitelistRequest(nodeAddress: nodeAddress, providerAddress: providerAddress, amount: $0) }
    }

    /// The request that decides what can be done with the node now: the latest one sent to it.
    public static func latest(requests: [WhitelistRequest], nodeAddress: String) -> WhitelistRequest? {
        requests
            .filter { $0.nodeAddress == nodeAddress }
            .max { ($0.requestedAt ?? .distantPast) < ($1.requestedAt ?? .distantPast) }
    }

    /// Whether a request to the node may still be answered. One the account `sent` in the last day waits until RUNEBond
    /// reports it as rejected: a status this app does not know, or an approval the node does not show yet, is no reason
    /// to pay again.
    static func isPending(requests: [WhitelistRequest], sent: [SentWhitelistRequest], nodeAddress: String, now: Date) -> Bool {
        // `requests` may have been put together before the latest of `sent`
        let requests = RunebondRequests.merge(reported: requests, sent: sent, now: now)
        let status = latest(requests: requests, nodeAddress: nodeAddress)?.status

        return status == .pending || (RunebondRequests.isRecent(sent: sent, nodeAddress: nodeAddress, now: now) && status != .rejected)
    }

    /// As above, with RUNEBond's answer from `requests`. The history is read again, through `sent`, after the answer: a
    /// request sent while waiting for it counts.
    static func isPending(
        nodeAddress: String, now: Date, sent: () throws -> [SentWhitelistRequest],
        requests: ([SentWhitelistRequest]) async throws -> [WhitelistRequest]
    ) async throws -> Bool {
        let requests = try await requests(sent())
        return try isPending(requests: requests, sent: sent(), nodeAddress: nodeAddress, now: now)
    }

    /// The check before a send. A history that cannot be read counts as a waiting request. Without RUNEBond's answer a recent
    /// request does too; with none, RUNEBond being out does not stop the first request. Throws on cancellation only.
    static func mayBePending(
        nodeAddress: String, now: Date, sent: () throws -> [SentWhitelistRequest],
        requests: ([SentWhitelistRequest]) async throws -> [WhitelistRequest]
    ) async throws -> Bool {
        guard let sentBefore = try? sent() else {
            return true
        }

        let reported: [WhitelistRequest]?

        do {
            reported = try await requests(sentBefore)
        } catch {
            try Task.checkCancellation()
            reported = nil
        }

        // read again: one may have been sent while waiting for the answer
        guard let sentAfter = try? sent() else {
            return true
        }

        if let reported {
            return isPending(requests: reported, sent: sentAfter, nodeAddress: nodeAddress, now: now)
        }

        return RunebondRequests.isRecent(sent: sentBefore + sentAfter, nodeAddress: nodeAddress, now: now)
    }

    /// Whether the account sent the node a request between two reads of its history, nil being one that failed: what was
    /// sent is then not known, and counts. Only a new request does, as an earlier one may have been rejected since.
    static func mayBeSentBetween(before: [SentWhitelistRequest]?, after: [SentWhitelistRequest]?, nodeAddress: String) -> Bool {
        guard let before, let after else {
            return true
        }

        let known = Set(before.map { $0.txId.uppercased() })
        return after.contains { $0.nodeAddress == nodeAddress && !known.contains($0.txId.uppercased()) }
    }
}

public enum WhitelistRequestError: Equatable, Sendable {
    case alreadyWhitelisted
    case requestPending
    case insufficientBalance
    case belowMinimum
    case tooPrecise

    /// The sentence that explains the error; nil for `belowMinimum`, which the host words with the minimum.
    public func text(decimals: Int) -> String? {
        switch self {
        case .alreadyWhitelisted: return String(localized: "thorchain.bond.request.error.already_whitelisted", bundle: .module)
        case .requestPending: return String(localized: "thorchain.bond.request.error.pending", bundle: .module)
        case .insufficientBalance: return String(localized: "thorchain.bond.request.error.balance", bundle: .module)
        case .tooPrecise: return ThorChainBondError.tooPrecise.text(decimals: decimals)
        case .belowMinimum: return nil
        }
    }
}

/// The request was not signed: it would be paid for nothing.
struct WhitelistRequestRefused: PluginDescribedError, Equatable {
    let error: WhitelistRequestError
    let decimals: Int

    var pluginErrorDescription: PluginErrorDescription {
        error.text(decimals: decimals).map { .custom($0) } ?? .insufficientBalance
    }
}
