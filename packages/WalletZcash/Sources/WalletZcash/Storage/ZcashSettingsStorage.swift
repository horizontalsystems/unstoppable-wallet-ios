import MarketKit
import WalletCore

/// The Zcash settings kept outside the Zcash tables, each under the key it had in core: the selected node and the
/// auto-select flag in the blockchain settings, the rewind and debug migration flags in the user defaults.
class ZcashSettingsStorage {
    private static let keyNode = "zcash-node"
    private static let keyEndpointAutoSelect = "endpoint-auto-select"
    private static let keyAlwaysPendingRewind = "z_cash_always_pending_rewind"
    /// Written by core's "Emulate ZEC Migration" debug toggle; only read here.
    private static let keyEmulateMigration = "emulate-zcash-migration"

    private let blockchainSettingsStorage: BlockchainSettingsStorage
    private let userDefaultsStorage: UserDefaultsStorage?

    init(blockchainSettingsStorage: BlockchainSettingsStorage, userDefaultsStorage: UserDefaultsStorage? = nil) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.userDefaultsStorage = userDefaultsStorage
    }

    func nodeUrl(blockchainType: BlockchainType) -> String? {
        blockchainSettingsStorage.value(blockchainType: blockchainType, key: Self.keyNode)
    }

    func save(nodeUrl: String, blockchainType: BlockchainType) {
        blockchainSettingsStorage.save(value: nodeUrl, blockchainType: blockchainType, key: Self.keyNode)
    }

    /// Explicit values win; an absent or malformed record reads as on (a corrupted record must not flip the feature).
    var endpointAutoSelectEnabled: Bool {
        get {
            switch blockchainSettingsStorage.value(blockchainType: .zcash, key: Self.keyEndpointAutoSelect) {
            case "false": return false
            default: return true
            }
        }
        set {
            blockchainSettingsStorage.save(value: newValue ? "true" : "false", blockchainType: .zcash, key: Self.keyEndpointAutoSelect)
        }
    }

    var alwaysPendingRewind: Bool {
        get { userDefaultsStorage?.value(for: Self.keyAlwaysPendingRewind) ?? false }
        set { userDefaultsStorage?.set(value: newValue, for: Self.keyAlwaysPendingRewind) }
    }

    var emulateMigration: Bool {
        userDefaultsStorage?.value(for: Self.keyEmulateMigration) ?? false
    }
}
