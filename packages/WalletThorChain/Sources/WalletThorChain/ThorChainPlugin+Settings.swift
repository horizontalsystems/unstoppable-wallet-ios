import Combine
import Foundation
import WalletCore

/// The host supplies the Blockchain settings rows and the endpoint screen through `endpointSelection(blockchainType:)`;
/// the plugin only announces a new endpoint selection of either network.
extension ThorChainPlugin: NetworkSettingsCapability {
    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        endpointUpdatedPublisher
    }
}

/// The `thorchain_sync_source` section: `{"blockchain_type_id": ..., "name": ..., "auto_select": ...}`, the THORChain
/// endpoint family and the optional Auto-Select flag. It has no secrets, so the plain and the file form are the same JSON.
/// Maya's selection is not backed up.
extension ThorChainPlugin: SettingsBackupCapability {
    public var settingsBackupKey: String {
        "thorchain_sync_source"
    }

    public func settingsBackupSection(includeCustomNodes: Bool) throws -> Data {
        let backup = includeCustomNodes ? thorChainEndpointManager.backup : ThorChainEndpointManager.EndpointBackup(familyId: nil)
        return try JSONEncoder().encode(backup)
    }

    public func encryptSettingsBackupSection(_ section: Data, crypto _: BackupSectionCrypto) throws -> Data {
        section
    }

    /// A section that does not decode reads as the empty one.
    public func decryptSettingsBackupSection(_ section: Data?, crypto _: BackupSectionCrypto) throws -> Data {
        let backup = Self.endpointBackup(section: section) ?? ThorChainEndpointManager.EndpointBackup(familyId: nil)
        return try JSONEncoder().encode(backup)
    }

    public func restoreSettingsBackupSection(_ section: Data) {
        guard let backup = Self.endpointBackup(section: section) else {
            return
        }

        thorChainEndpointManager.restore(backup: backup)
    }

    /// The endpoint families are built in; there are no custom nodes.
    public var customNodeCount: Int {
        0
    }

    public func customNodeCount(section _: Data) -> Int {
        0
    }

    private static func endpointBackup(section: Data?) -> ThorChainEndpointManager.EndpointBackup? {
        section.flatMap { try? JSONDecoder().decode(ThorChainEndpointManager.EndpointBackup.self, from: $0) }
    }
}
