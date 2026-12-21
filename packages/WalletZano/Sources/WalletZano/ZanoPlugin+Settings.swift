import Combine
import Foundation
import WalletCore

/// The host supplies the Blockchain settings row and the node screen through `nodeSettings`; the plugin only announces
/// a new node selection.
extension ZanoPlugin: NetworkSettingsCapability {
    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        nodeManager.nodePublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}

/// The `zano_nodes` section: `{"selected": [...], "custom": [...]}`. A Zano node has no secrets, so the plain and the
/// file form are the same JSON.
extension ZanoPlugin: SettingsBackupCapability {
    public var settingsBackupKey: String {
        "zano_nodes"
    }

    public func settingsBackupSection(includeCustomNodes: Bool) throws -> Data {
        let backup: ZanoNodeManager.NodeBackup

        if includeCustomNodes {
            backup = ZanoNodeManager.NodeBackup(selected: nodeManager.selectedNodes, custom: nodeManager.encode(nodes: nodeManager.customNodeRecords))
        } else {
            backup = ZanoNodeManager.NodeBackup(selected: [], custom: [])
        }

        return try JSONEncoder().encode(backup)
    }

    public func encryptSettingsBackupSection(_ section: Data, crypto _: BackupSectionCrypto) throws -> Data {
        section
    }

    /// A section that does not decode reads as the empty one.
    public func decryptSettingsBackupSection(_ section: Data?, crypto _: BackupSectionCrypto) throws -> Data {
        let backup = Self.nodeBackup(section: section) ?? ZanoNodeManager.NodeBackup(selected: [], custom: [])
        return try JSONEncoder().encode(backup)
    }

    public func restoreSettingsBackupSection(_ section: Data) {
        guard let backup = Self.nodeBackup(section: section) else {
            return
        }

        nodeManager.restore(selected: backup.selected, custom: nodeManager.decode(nodes: backup.custom))
    }

    public var customNodeCount: Int {
        nodeManager.customNodeRecords.count
    }

    public func customNodeCount(section: Data) -> Int {
        Self.nodeBackup(section: section)?.custom.count ?? 0
    }

    private static func nodeBackup(section: Data?) -> ZanoNodeManager.NodeBackup? {
        section.flatMap { try? JSONDecoder().decode(ZanoNodeManager.NodeBackup.self, from: $0) }
    }
}
