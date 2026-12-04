import Combine
import Foundation
import MarketKit
import SwiftUI
import WalletCore

extension MoneroPlugin: NetworkSettingsCapability {
    public func networkSettingsItems() -> [NetworkSettingsItem] {
        [
            NetworkSettingsItem(
                blockchainType: .monero,
                title: nodeManager.node(blockchainType: .monero).name,
                openStatEvent: .openBlockchainSettingsMonero,
                destination: { blockchain, isPresented in
                    AnyView(MoneroNetworkView(blockchain: blockchain, isPresented: isPresented))
                }
            ),
        ]
    }

    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        nodeManager.nodePublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    /// A Monero wallet that does not sync offers the node selection.
    public func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        guard wallet.token.blockchainType == .monero else {
            return nil
        }

        let blockchain = wallet.token.blockchain

        return { isPresented in
            AnyView(MoneroNetworkView(blockchain: blockchain, isPresented: isPresented))
        }
    }
}

/// The `monero_nodes` section: `{"selected": [...], "custom": [...]}`. A custom node's password is the only secret: the
/// file form holds it encrypted with the backup's passphrase, the plain form as text.
extension MoneroPlugin: SettingsBackupCapability {
    public var settingsBackupKey: String {
        "monero_nodes"
    }

    public func settingsBackupSection(includeCustomNodes: Bool) throws -> Data {
        let backup: MoneroNodeManager.PlainNodeBackup

        if includeCustomNodes {
            backup = MoneroNodeManager.PlainNodeBackup(selected: nodeManager.selectedNodes, custom: nodeManager.customNodeRecords.map { .init(record: $0) })
        } else {
            backup = MoneroNodeManager.PlainNodeBackup(selected: [], custom: [])
        }

        return try JSONEncoder().encode(backup)
    }

    public func encryptSettingsBackupSection(_ section: Data, crypto: BackupSectionCrypto) throws -> Data {
        let plain = try JSONDecoder().decode(MoneroNodeManager.PlainNodeBackup.self, from: section)
        let custom = try nodeManager.encrypt(nodes: plain.custom.map(\.record), crypto: crypto)

        return try JSONEncoder().encode(MoneroNodeManager.NodeBackup(selected: plain.selected, custom: custom))
    }

    /// A section that does not decode reads as the empty one; a password that does not decrypt fails the restore.
    public func decryptSettingsBackupSection(_ section: Data?, crypto: BackupSectionCrypto) throws -> Data {
        let backup = section.flatMap { try? JSONDecoder().decode(MoneroNodeManager.NodeBackup.self, from: $0) } ?? MoneroNodeManager.NodeBackup(selected: [], custom: [])
        let custom = try nodeManager.decrypt(nodes: backup.custom, crypto: crypto)

        return try JSONEncoder().encode(MoneroNodeManager.PlainNodeBackup(selected: backup.selected, custom: custom.map { .init(record: $0) }))
    }

    public func restoreSettingsBackupSection(_ section: Data) {
        guard let backup = Self.plainNodeBackup(section: section) else {
            return
        }

        nodeManager.restore(selected: backup.selected, custom: backup.custom.map(\.record))
    }

    public var customNodeCount: Int {
        nodeManager.customNodes(blockchainType: nil).count
    }

    public func customNodeCount(section: Data) -> Int {
        Self.plainNodeBackup(section: section)?.custom.count ?? 0
    }

    private static func plainNodeBackup(section: Data) -> MoneroNodeManager.PlainNodeBackup? {
        try? JSONDecoder().decode(MoneroNodeManager.PlainNodeBackup.self, from: section)
    }
}
