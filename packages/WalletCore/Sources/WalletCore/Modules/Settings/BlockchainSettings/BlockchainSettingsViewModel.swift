import Combine
import Foundation
import MarketKit
import RxRelay
import RxSwift

class BlockchainSettingsViewModel: ObservableObject {
    private let evmBlockchainManager: EvmBlockchainManager
    private let evmSyncSourceManager: EvmSyncSourceManager
    private let registry: BlockchainRegistry
    private let marketKit: MarketKit.Kit
    private let disposeBag = DisposeBag()
    private var cancellables = Set<AnyCancellable>()

    @Published var evmItems: [Item] = []
    @Published var standardItems: [Item] = []
    @Published var tronItem: Item?
    @Published var afterSyncSourcesItems: [Item] = []

    init(evmBlockchainManager: EvmBlockchainManager, evmSyncSourceManager: EvmSyncSourceManager, registry: BlockchainRegistry, marketKit: MarketKit.Kit) {
        self.evmBlockchainManager = evmBlockchainManager
        self.evmSyncSourceManager = evmSyncSourceManager
        self.registry = registry
        self.marketKit = marketKit

        subscribe(MainScheduler.instance, disposeBag, evmSyncSourceManager.syncSourceObservable) { [weak self] blockchainType in
            if blockchainType == .tron {
                self?.syncTronItem()
            } else {
                self?.syncEvmItems()
            }
        }
        for capability in registry.networkSettingsCapabilities {
            capability.networkSettingsUpdated
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in
                    self?.syncPluginItems()
                }
                .store(in: &cancellables)
        }

        syncPluginItems()
        syncEvmItems()
        syncTronItem()
    }

    private func syncPluginItems() {
        var standardItems = [Item]()
        var afterSyncSourcesItems = [Item]()

        for item in registry.networkSettingsItems() {
            if let blockchain = try? marketKit.blockchain(uid: item.blockchainType.uid) {
                switch item.placement {
                case .standard: standardItems.append(.init(blockchain: blockchain, type: .plugin(item)))
                case .afterSyncSources: afterSyncSourcesItems.append(.init(blockchain: blockchain, type: .plugin(item)))
                }
            }
        }

        self.standardItems = standardItems.sorted { $0.blockchain.type.order < $1.blockchain.type.order }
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
            case let .plugin(item): return item.title
            }
        }
    }

    enum ItemType {
        case evm(syncSource: EvmSyncSource, autoSelect: Bool)
        case plugin(NetworkSettingsItem)
    }
}
