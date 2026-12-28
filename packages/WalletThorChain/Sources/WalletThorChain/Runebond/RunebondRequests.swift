import Foundation
import ThorChainKit
import WalletCore

/// The account's whitelist requests, from what RUNEBond reports and what the account itself sent. RUNEBond learns of a
/// request from the chain, a little after it is sent. Until then the account's own history is the only record of it, and
/// what keeps the user from paying for a second request to the same node.
public enum RunebondRequests {
    /// A request RUNEBond still does not report after this long is not coming: the user may ask again.
    private static let unreportedWait: TimeInterval = 24 * 60 * 60
    private static let day: TimeInterval = 24 * 60 * 60
    /// A refusal is news for a while, then history.
    private static let rejectedShown: TimeInterval = 30 * day

    /// The requests among the account's own `transactions`. A failed one is left out; one still on its way counts.
    static func sent(transactions: [ThorChainKit.Transaction], walletAddress: String, decimals: Int) -> [SentWhitelistRequest] {
        transactions.compactMap { transaction in
            guard !ThorChainTransactionRecord.isFailed(transaction),
                  transaction.incoming.contains(where: { $0.address == walletAddress }),
                  transaction.outgoing.contains(where: { $0.address == RunebondConfig.address }),
                  let (nodeAddress, amount) = RunebondMemo.parse(transaction.memo, walletAddress: walletAddress),
                  let intendedBond = Decimal(bigUInt: amount, decimals: decimals)
            else {
                return nil
            }

            return SentWhitelistRequest(nodeAddress: nodeAddress, intendedBond: intendedBond, txId: transaction.transactionId.hash, sentAt: transaction.timestamp)
        }
    }

    /// Whether the account sent a request to the node that RUNEBond may still not have dealt with.
    static func isRecent(sent: [SentWhitelistRequest], nodeAddress: String, now: Date) -> Bool {
        sent.contains { $0.nodeAddress == nodeAddress && now.timeIntervalSince($0.sentAt) < unreportedWait }
    }

    /// Newest first.
    static func merge(reported: [WhitelistRequest], sent: [SentWhitelistRequest], now: Date) -> [WhitelistRequest] {
        let reportedTxIds = Set(reported.compactMap { $0.txId?.uppercased() })

        let unreported = sent
            .filter { request in
                guard !reportedTxIds.contains(request.txId.uppercased()), now.timeIntervalSince(request.sentAt) < unreportedWait else {
                    return false
                }

                // RUNEBond keeps one record per node, with the latest request: an earlier one is not waiting for anything
                return !reported.contains { $0.nodeAddress == request.nodeAddress && ($0.requestedAt ?? .distantPast) >= request.sentAt }
            }
            .map {
                WhitelistRequest(
                    nodeAddress: $0.nodeAddress,
                    intendedBond: $0.intendedBond,
                    status: .pending,
                    requestedAt: $0.sentAt,
                    expiresAt: $0.sentAt.addingTimeInterval(TimeInterval(RunebondConfig.default.requestExpiryDays) * day),
                    txId: $0.txId
                )
            }

        return newestFirst(unreported + reported)
    }

    /// The latest request to each node, when it still asks something of the user: one that waits for the operator, one
    /// that was approved and waits for the bond, and a recent refusal.
    public static func shown(requests: [WhitelistRequest], now: Date) -> [WhitelistRequest] {
        var addresses = Set<String>()

        return newestFirst(requests)
            .filter { addresses.insert($0.nodeAddress).inserted }
            .filter {
                switch $0.status {
                case .pending, .approved: return true
                case .rejected: return now.timeIntervalSince($0.requestedAt ?? .distantPast) < rejectedShown
                case .bonded, .unknown: return false
                }
            }
    }

    private static func newestFirst(_ requests: [WhitelistRequest]) -> [WhitelistRequest] {
        requests.sorted { ($0.requestedAt ?? .distantPast) > ($1.requestedAt ?? .distantPast) }
    }
}
