import MarketKit

public class BlockchainSettingsStorage {
    private let storage: BlockchainSettingRecordStorage

    private let keyEvmSyncSource = "evm-sync-source"
    private let keyEndpointAutoSelect = "endpoint-auto-select"

    public init(storage: BlockchainSettingRecordStorage) {
        self.storage = storage
    }
}

extension BlockchainSettingsStorage {
    func evmSyncSourceUrl(blockchainType: BlockchainType) -> String? {
        try? storage.record(blockchainUid: blockchainType.uid, key: keyEvmSyncSource).map(\.value)
    }

    func save(evmSyncSourceUrl: String, blockchainType: BlockchainType) {
        let record = BlockchainSettingRecord(blockchainUid: blockchainType.uid, key: keyEvmSyncSource, value: evmSyncSourceUrl)
        try? storage.save(record: record)
    }

    /// The explicitly stored endpoint auto-select flag, or `nil` when none is stored (or it is malformed): the caller
    /// derives its own default, so a corrupted record must not flip the feature. Read by `EvmSyncSourceManager` for
    /// EVM chains and Tron. Zcash reads the same key through `ZcashSettingsStorage` (`packages/WalletZcash`); Monero
    /// stores its flag under its own key, `keyAutoSelect` ("monero-auto-select") in `MoneroNodeManager`
    /// (`packages/WalletMonero`).
    func endpointAutoSelectValue(blockchainType: BlockchainType) -> Bool? {
        switch try? storage.record(blockchainUid: blockchainType.uid, key: keyEndpointAutoSelect)?.value {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    func save(endpointAutoSelectEnabled: Bool, blockchainType: BlockchainType) {
        let record = BlockchainSettingRecord(blockchainUid: blockchainType.uid, key: keyEndpointAutoSelect, value: endpointAutoSelectEnabled ? "true" : "false")
        try? storage.save(record: record)
    }

    /// A plugin-owned setting of `blockchainType`, stored under the plugin's own key.
    public func value(blockchainType: BlockchainType, key: String) -> String? {
        try? storage.record(blockchainUid: blockchainType.uid, key: key).map(\.value)
    }

    public func save(value: String, blockchainType: BlockchainType, key: String) {
        let record = BlockchainSettingRecord(blockchainUid: blockchainType.uid, key: key, value: value)
        try? storage.save(record: record)
    }
}
