import BitcoinCore
import Combine
import Foundation
import MarketKit
import RxRelay
import RxSwift

class BlockchainSettingsViewModel: ObservableObject {
    private let btcBlockchainManager: BtcBlockchainManager
    private let evmBlockchainManager: EvmBlockchainManager
    private let evmSyncSourceManager: EvmSyncSourceManager
    private let zcashNodeManager: ZcashNodeManager
    private let registry: BlockchainRegistry
    private let marketKit: MarketKit.Kit
    private let disposeBag = DisposeBag()
    private var cancellables = Set<AnyCancellable>()

    @Published var evmItems: [Item] = []
    @Published var btcItems: [Item] = []
    @Published var tronItem: Item?
    @Published var afterSyncSourcesItems: [Item] = []

    init(btcBlockchainManager: BtcBlockchainManager, evmBlockchainManager: EvmBlockchainManager, evmSyncSourceManager: EvmSyncSourceManager, zcashNodeManager: ZcashNodeManager, registry: BlockchainRegistry, marketKit: MarketKit.Kit) {
        self.btcBlockchainManager = btcBlockchainManager
        self.evmBlockchainManager = evmBlockchainManager
        self.evmSyncSourceManager = evmSyncSourceManager
        self.zcashNodeManager = zcashNodeManager
        self.registry = registry
        self.marketKit = marketKit

        subscribe(MainScheduler.instance, disposeBag, btcBlockchainManager.restoreModeUpdatedObservable) { [weak self] _ in self?.syncBtcItems() }
        subscribe(MainScheduler.instance, disposeBag, evmSyncSourceManager.syncSourceObservable) { [weak self] blockchainType in
            if blockchainType == .tron {
                self?.syncTronItem()
            } else {
                self?.syncEvmItems()
            }
        }
        zcashNodeManager.nodeUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncBtcItems()
            }
            .store(in: &cancellables)
        for capability in registry.networkSettingsCapabilities {
            capability.networkSettingsUpdated
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in
                    self?.syncBtcItems()
                }
                .store(in: &cancellables)
        }

        syncBtcItems()
        syncEvmItems()
        syncTronItem()
    }

    private func syncBtcItems() {
        var items = btcBlockchainManager.allBlockchains
            .map { blockchain in
                let restoreMode = btcBlockchainManager.restoreMode(blockchainType: blockchain.type)
                return Item(blockchain: blockchain, type: .btc(restoreMode: restoreMode))
            }

        if let blockchain = try? marketKit.blockchain(uid: BlockchainType.zcash.uid) {
            let zcashNode = zcashNodeManager.node(blockchainType: .zcash)
            items.append(.init(blockchain: blockchain, type: .zcash(node: zcashNode)))
        }

        var afterSyncSourcesItems = [Item]()

        for capability in registry.networkSettingsCapabilities {
            for item in capability.networkSettingsItems() {
                if let blockchain = try? marketKit.blockchain(uid: item.blockchainType.uid) {
                    switch item.placement {
                    case .standard: items.append(.init(blockchain: blockchain, type: .plugin(item)))
                    case .afterSyncSources: afterSyncSourcesItems.append(.init(blockchain: blockchain, type: .plugin(item)))
                    }
                }
            }
        }

        btcItems = items.sorted { $0.blockchain.type.order < $1.blockchain.type.order }
        self.afterSyncSourcesItems = afterSyncSourcesItems
    }

    private func syncEvmItems() {
        evmItems = evmBlockchainManager.allBlockchains
            .map { blockchain in
                let syncSource = evmSyncSourceManager.syncSource(blockchainType: blockchain.type)
                let autoSelect = evmSyncSourceManager.autoSelectEnabled(blockchainType: blockchain.type)
                return Item(blockchain: blockchain, type: .evm(syncSource: syncSource, autoSelect: autoSelect))
            }
            .sorted { $0.blockchain.type.order < $1.blockchain.type.order }
    }

    private func syncTronItem() {
        guard let blockchain = try? marketKit.blockchain(uid: BlockchainType.tron.uid) else { return }
        let syncSource = evmSyncSourceManager.syncSource(blockchainType: .tron)
        let autoSelect = evmSyncSourceManager.autoSelectEnabled(blockchainType: .tron)
        tronItem = Item(blockchain: blockchain, type: .evm(syncSource: syncSource, autoSelect: autoSelect))
    }
}

extension BlockchainSettingsViewModel {
    struct Item {
        let blockchain: Blockchain
        let type: ItemType

        var title: String {
            switch type {
            case let .evm(syncSource, autoSelect): return autoSelect ? "evm_network.auto".localized : syncSource.name
            case let .btc(restoreMode): return restoreMode.title(blockchain: blockchain)
            case let .zcash(node): return node.name
            case let .plugin(item): return item.title
            }
        }
    }

    enum ItemType {
        case evm(syncSource: EvmSyncSource, autoSelect: Bool)
        case btc(restoreMode: BtcRestoreMode)
        case zcash(node: ZcashNode)
        case plugin(NetworkSettingsItem)
    }
}
