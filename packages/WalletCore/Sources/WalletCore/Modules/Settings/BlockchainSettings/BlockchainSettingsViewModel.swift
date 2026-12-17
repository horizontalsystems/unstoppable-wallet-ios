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
    private let registry: BlockchainRegistry
    private let marketKit: MarketKit.Kit
    private let disposeBag = DisposeBag()
    private var cancellables = Set<AnyCancellable>()

    @Published var btcItems: [Item] = []
    /// The second section: the EVM chains, Tron and the plugin rows placed with them, all in blockchain order, as on Android
    @Published var otherItems: [Item] = []

    private var evmItems: [Item] = []
    private var tronItem: Item?
    private var withSyncSourcesItems: [Item] = []

    init(btcBlockchainManager: BtcBlockchainManager, evmBlockchainManager: EvmBlockchainManager, evmSyncSourceManager: EvmSyncSourceManager, registry: BlockchainRegistry, marketKit: MarketKit.Kit) {
        self.btcBlockchainManager = btcBlockchainManager
        self.evmBlockchainManager = evmBlockchainManager
        self.evmSyncSourceManager = evmSyncSourceManager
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

        var withSyncSourcesItems = [Item]()

        for item in registry.networkSettingsItems() {
            if let blockchain = try? marketKit.blockchain(uid: item.blockchainType.uid) {
                switch item.placement {
                case .standard: items.append(.init(blockchain: blockchain, type: .plugin(item)))
                case .withSyncSources: withSyncSourcesItems.append(.init(blockchain: blockchain, type: .plugin(item)))
                }
            }
        }

        btcItems = items.sorted { $0.blockchain.type.order < $1.blockchain.type.order }
        self.withSyncSourcesItems = withSyncSourcesItems
        syncOtherItems()
    }

    private func syncEvmItems() {
        evmItems = evmBlockchainManager.allBlockchains
            .map { blockchain in
                let syncSource = evmSyncSourceManager.syncSource(blockchainType: blockchain.type)
                let autoSelect = evmSyncSourceManager.autoSelectEnabled(blockchainType: blockchain.type)
                return Item(blockchain: blockchain, type: .evm(syncSource: syncSource, autoSelect: autoSelect))
            }

        syncOtherItems()
    }

    private func syncTronItem() {
        guard let blockchain = try? marketKit.blockchain(uid: BlockchainType.tron.uid) else { return }
        let syncSource = evmSyncSourceManager.syncSource(blockchainType: .tron)
        let autoSelect = evmSyncSourceManager.autoSelectEnabled(blockchainType: .tron)
        tronItem = Item(blockchain: blockchain, type: .evm(syncSource: syncSource, autoSelect: autoSelect))
        syncOtherItems()
    }

    private func syncOtherItems() {
        otherItems = (evmItems + (tronItem.map { [$0] } ?? []) + withSyncSourcesItems)
            .sorted { $0.blockchain.type.order < $1.blockchain.type.order }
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
            case let .plugin(item): return item.title
            }
        }
    }

    enum ItemType {
        case evm(syncSource: EvmSyncSource, autoSelect: Bool)
        case btc(restoreMode: BtcRestoreMode)
        case plugin(NetworkSettingsItem)
    }
}
