import Combine
import Foundation
import MarketKit
import SwiftUI
import WalletCore

extension ZanoPlugin: NetworkSettingsCapability {
    public func networkSettingsItems() -> [NetworkSettingsItem] {
        [
            NetworkSettingsItem(
                blockchainType: .zano,
                title: nodeManager.node(blockchainType: .zano).name,
                openStatEvent: .openBlockchainSettingsZano,
                destination: { blockchain, isPresented in
                    AnyView(ZanoNetworkView(blockchain: blockchain, isPresented: isPresented))
                }
            ),
        ]
    }

    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        nodeManager.nodePublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    /// A Zano wallet that does not sync offers the node selection.
    public func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        guard wallet.token.blockchainType == .zano else {
            return nil
        }

        let blockchain = wallet.token.blockchain

        return { isPresented in
            AnyView(ZanoNetworkView(blockchain: blockchain, isPresented: isPresented))
        }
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
