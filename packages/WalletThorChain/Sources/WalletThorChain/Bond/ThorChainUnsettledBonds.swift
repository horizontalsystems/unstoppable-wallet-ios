import Foundation
import ThorChainKit

/// Bonds and unbonds this account sent whose outcome the chain has not told yet. A second one to the same node is not a
/// retry but a second transaction, and RUNE bonded twice cannot be taken back while the node is active.
enum ThorChainUnsettledBonds {
    /// The kit gives up on a transaction the node does not know after half an hour. One the node has but the indexer does
    /// not report would stay pending for as long as the indexer is out; by then the node's own figures tell its outcome.
    private static let holdInterval: TimeInterval = 60 * 60

    static func exists(transactions: [ThorChainKit.Transaction], nodeAddress: String, now: Date) -> Bool {
        transactions.contains {
            $0.isSentLocally
                && $0.timestamp > now.addingTimeInterval(-holdInterval)
                && ["bond", "unbond"].contains($0.type)
                && ThorChainKit.BondMemo.parse($0.memo)?.nodeAddress.caseInsensitiveCompare(nodeAddress) == .orderedSame
        }
    }
}
