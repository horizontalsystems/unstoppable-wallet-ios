import Foundation
import MarketKit

/// Generated (`nonExisting`) swap destinations, kept per account, chain and kind so every re-preview of one
/// operation names the same address. An entry is filed under the account it was derived for and handed back
/// carrying that account, so `DestinationHelper` names it only while that account is active.
final class USwapTemporaryDestinationCache {
    private struct Key: Hashable {
        let accountId: String
        let blockchainType: BlockchainType
        let shielded: Bool
    }

    private let lock = NSLock()
    private var addresses = [Key: String]()

    func temporary(accountId: String?, blockchainType: BlockchainType, shielded: Bool) -> DestinationHelper.Destination? {
        guard let accountId else {
            return nil
        }

        let key = Key(accountId: accountId, blockchainType: blockchainType, shielded: shielded)

        return lock.withLock { addresses[key] }
            .map { DestinationHelper.Destination(address: $0, type: .nonExisting, accountId: accountId) }
    }

    /// Keeps only a generated address bound to an account, under that account (which may differ from the one read).
    func store(_ destination: DestinationHelper.Destination, blockchainType: BlockchainType, shielded: Bool) {
        guard destination.type == .nonExisting, let accountId = destination.accountId else {
            return
        }

        let key = Key(accountId: accountId, blockchainType: blockchainType, shielded: shielded)
        lock.withLock { addresses[key] = destination.address }
    }
}
