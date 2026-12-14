import Foundation
import HsExtensions
import MarketKit

/// The addresses recently sent to on each network, and whether the Enter Address screen shows them
final class RecentAddressManager {
    static let defaultShowRecentAddresses = true

    private let storage: RecentAddressStorage
    private let localStorage: LocalStorage
    /// Runs the saves one after another; reads go through it too
    private let queue = DispatchQueue(label: "\(AppConfig.label).recent_address_manager", qos: .utility)

    @PostPublished var showRecentAddresses: Bool {
        didSet {
            localStorage.showRecentAddresses = showRecentAddresses
        }
    }

    init(storage: RecentAddressStorage, localStorage: LocalStorage) {
        self.storage = storage
        self.localStorage = localStorage
        showRecentAddresses = localStorage.showRecentAddresses
    }
}

extension RecentAddressManager {
    /// Saved whether or not the addresses are shown: the setting only hides the tab. Called when the send succeeds.
    /// Fire and forget on the manager's serial queue: saves land in the order of the sends, dated at the send, and
    /// outlive the screen that started them
    func saveInBackground(address: String, blockchainType: BlockchainType) {
        guard !address.isEmpty else {
            return
        }

        let storage = storage
        let blockchainUid = blockchainType.uid
        let date = Date()

        queue.async {
            try? storage.save(address: address, blockchainUid: blockchainUid, date: date)
        }
    }

    /// Newest first; none while the setting is off. Synchronous, through the manager's serial queue: it waits for
    /// the saves already queued, each a small write, so the wait is short, and a page opened right after a send lists
    /// that send. Never called from the queue itself
    func addresses(blockchainType: BlockchainType) -> [String] {
        guard showRecentAddresses else {
            return []
        }

        dispatchPrecondition(condition: .notOnQueue(queue))

        return queue.sync {
            (try? storage.addresses(blockchainUid: blockchainType.uid)) ?? []
        }
    }
}
