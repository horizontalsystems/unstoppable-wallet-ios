import Combine
import Foundation
import MarketKit
import SwiftUI
import WalletCore

extension ThorChainPlugin: NetworkSettingsCapability {
    /// The THORChain row, and the Maya row once Maya has a second endpoint family: a single family leaves nothing to
    /// select. Both are listed after the built-in sync-source rows (`.afterSyncSources`).
    public func networkSettingsItems() -> [NetworkSettingsItem] {
        var items = [NetworkSettingsItem]()

        if let endpointFamily = try? thorChainEndpointManager.endpointFamily() {
            items.append(item(blockchainType: .thorChain, title: endpointFamily.id))
        }

        if let endpointFamilies = try? mayaChainEndpointManager.endpointFamilies(), endpointFamilies.count > 1,
           let endpointFamily = try? mayaChainEndpointManager.endpointFamily()
        {
            items.append(item(blockchainType: .mayaChain, title: endpointFamily.id))
        }

        return items
    }

    public var networkSettingsUpdated: AnyPublisher<Void, Never> {
        endpointUpdatedPublisher
    }

    /// A THORChain or Maya wallet that does not sync offers the endpoint selection of its network.
    public func changeSourceDestination(wallet: Wallet) -> ((Binding<Bool>) -> AnyView)? {
        let blockchainType = wallet.token.blockchainType
        guard blockchainType == .thorChain || blockchainType == .mayaChain else {
            return nil
        }

        let blockchain = wallet.token.blockchain
        let endpointManager = endpointManager(blockchainType: blockchainType)

        return { isPresented in
            AnyView(ThorChainNetworkView(blockchain: blockchain, endpointManager: endpointManager, isPresented: isPresented))
        }
    }

    private func item(blockchainType: BlockchainType, title: String) -> NetworkSettingsItem {
        let endpointManager = endpointManager(blockchainType: blockchainType)

        return NetworkSettingsItem(
            blockchainType: blockchainType,
            title: title,
            openStatEvent: nil,
            placement: .afterSyncSources,
            destination: { blockchain, isPresented in
                AnyView(ThorChainNetworkView(blockchain: blockchain, endpointManager: endpointManager, isPresented: isPresented))
            }
        )
    }
}

/// The `thorchain_sync_source` section: `{"blockchain_type_id": ..., "name": ...}`, the THORChain endpoint family. It has
/// no secrets, so the plain and the file form are the same JSON. Maya's selection is not backed up.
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
