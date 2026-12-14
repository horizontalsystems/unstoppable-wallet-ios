import Foundation
import HsExtensions
import MarketKit

/// The addresses recently sent to on each network, and whether the Enter Address screen shows them
final class RecentAddressManager {
    static let defaultShowRecentAddresses = true

    private let storage: RecentAddressStorage
    private let localStorage: LocalStorage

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
    /// Saved whether or not the addresses are shown: the setting only hides the tab. Fire and forget, off the main
    /// thread: the detached task captures only the Sendable storage and plain values, and is not cancelled when the
    /// screen that started it closes
    func saveInBackground(address: String, blockchainType: BlockchainType) {
        guard !address.isEmpty else {
            return
        }

        let storage = storage
        let blockchainUid = blockchainType.uid

        Task.detached(priority: .utility) {
            try? storage.save(address: address, blockchainUid: blockchainUid)
        }
    }

    /// Newest first; none while the setting is off
    func addresses(blockchainType: BlockchainType) -> [String] {
        guard showRecentAddresses else {
            return []
        }

        return (try? storage.addresses(blockchainUid: blockchainType.uid)) ?? []
    }
}
