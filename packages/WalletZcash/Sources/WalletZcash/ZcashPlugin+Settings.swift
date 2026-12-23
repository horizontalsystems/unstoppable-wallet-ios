import Combine
import Foundation
import MarketKit
import WalletCore

/// The host supplies the Blockchain settings row and the node screen through `nodeSettings`; the plugin only announces
/// a new node selection.
extension ZcashPlugin: NetworkSettingsCapability {
    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        nodeManager.nodeUpdatedPublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}

/// The `zcash_endpoints` section: `{"selected": [...], "custom": [...], "auto_select": ...}`. Nothing in it is secret,
/// so the file form and the plain form are the same.
extension ZcashPlugin: SettingsBackupCapability {
    public var settingsBackupKey: String {
        "zcash_endpoints"
    }

    public func settingsBackupSection(includeCustomNodes: Bool) throws -> Data {
        let backup: ZcashNodeManager.NodeBackup

        if includeCustomNodes {
            backup = ZcashNodeManager.NodeBackup(selected: nodeManager.selectedNodes, custom: nodeManager.encode(nodes: nodeManager.customNodeRecords), autoSelect: nodeManager.autoSelectEnabled)
        } else {
            backup = ZcashNodeManager.NodeBackup(selected: [], custom: [], autoSelect: nil)
        }

        return try JSONEncoder().encode(backup)
    }

    public func encryptSettingsBackupSection(_ section: Data, crypto _: BackupSectionCrypto) throws -> Data {
        section
    }

    /// A section that is missing or does not decode reads as the empty one, which leaves the device's auto-select setting.
    public func decryptSettingsBackupSection(_ section: Data?, crypto _: BackupSectionCrypto) throws -> Data {
        let backup = section.flatMap { Self.nodeBackup(section: $0) } ?? ZcashNodeManager.NodeBackup(selected: [], custom: [], autoSelect: nil)
        return try JSONEncoder().encode(backup)
    }

    public func restoreSettingsBackupSection(_ section: Data) {
        guard let backup = Self.nodeBackup(section: section) else {
            return
        }

        nodeManager.restore(selected: backup.selected, custom: nodeManager.decode(nodes: backup.custom), autoSelect: backup.autoSelect)
    }

    public var customNodeCount: Int {
        nodeManager.customNodeRecords.count
    }

    public func customNodeCount(section: Data) -> Int {
        Self.nodeBackup(section: section)?.custom.count ?? 0
    }

    private static func nodeBackup(section: Data) -> ZcashNodeManager.NodeBackup? {
        try? JSONDecoder().decode(ZcashNodeManager.NodeBackup.self, from: section)
    }
}
