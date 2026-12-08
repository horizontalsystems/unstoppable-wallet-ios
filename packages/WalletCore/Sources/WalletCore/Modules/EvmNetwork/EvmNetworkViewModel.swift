import EvmKit
import Foundation
import MarketKit
import RxSwift

class EvmNetworkViewModel: ObservableObject {
    let blockchain: Blockchain
    private let evmSyncSourceManager = Core.shared.evmSyncSourceManager
    private let disposeBag = DisposeBag()

    let defaultSources: [EvmSyncSource]
    @Published var customSources: [EvmSyncSource] = []

    let autoSelectAvailable: Bool
    /// The effective Auto-Select value the pending toggle is compared with to decide what Save changes
    private var savedAutoSelectEnabled: Bool

    @Published var autoSelectEnabled: Bool {
        didSet {
            syncSaveEnabled()
        }
    }

    @Published var currentSource: EvmSyncSource {
        didSet {
            syncSaveEnabled()
        }
    }

    @Published var selectedSource: EvmSyncSource {
        didSet {
            syncSaveEnabled()
        }
    }

    @Published var saveEnabled = false

    init(blockchain: Blockchain) {
        self.blockchain = blockchain

        defaultSources = evmSyncSourceManager.defaultSyncSources(blockchainType: blockchain.type)

        autoSelectAvailable = evmSyncSourceManager.autoSelectSupported(blockchainType: blockchain.type)
        let autoSelectEnabled = evmSyncSourceManager.autoSelectEnabled(blockchainType: blockchain.type)
        savedAutoSelectEnabled = autoSelectEnabled
        self.autoSelectEnabled = autoSelectEnabled

        let currentSource = evmSyncSourceManager.syncSource(blockchainType: blockchain.type)
        self.currentSource = currentSource
        selectedSource = currentSource

        subscribe(disposeBag, evmSyncSourceManager.syncSourcesUpdatedObservable) { [weak self] blockchainType in
            guard let self, blockchainType == self.blockchain.type else { return }
            DispatchQueue.main.async { [weak self] in self?.syncCustomSources() }
        }

        syncCustomSources()
    }

    private func syncCustomSources() {
        customSources = evmSyncSourceManager.customSyncSources(blockchainType: blockchain.type)
    }

    private func syncSaveEnabled() {
        saveEnabled = autoSelectEnabled != savedAutoSelectEnabled || (!autoSelectEnabled && selectedSource != currentSource)
    }
}

extension EvmNetworkViewModel {
    /// Picking a source by hand means leaving Auto-Select; nothing is saved until Save
    func select(source: EvmSyncSource) {
        selectedSource = source

        if autoSelectEnabled {
            autoSelectEnabled = false
        }
    }

    func remove(syncSource: EvmSyncSource) {
        evmSyncSourceManager.delete(syncSource: syncSource, blockchainType: blockchain.type)
        stat(page: .blockchainSettingsEvm, event: .deleteCustomEvmSource(chainUid: blockchain.uid))

        // Without a stored flag, falling back from a deleted selected source to the first one turns Auto-Select on
        savedAutoSelectEnabled = evmSyncSourceManager.autoSelectEnabled(blockchainType: blockchain.type)

        if selectedSource == syncSource {
            selectedSource = defaultSources[0]
        }

        // Its didSet recomputes saveEnabled, after every other state above has its final value
        currentSource = evmSyncSourceManager.syncSource(blockchainType: blockchain.type)
    }

    func save() {
        evmSyncSourceManager.saveSelection(autoSelectEnabled: autoSelectEnabled, syncSource: selectedSource, blockchainType: blockchain.type)

        if autoSelectEnabled != savedAutoSelectEnabled {
            stat(page: .blockchainSettingsEvm, event: .toggleEvmAutoSelect(chainUid: blockchain.uid, enabled: autoSelectEnabled))
        }

        if !autoSelectEnabled, selectedSource != currentSource {
            let statName = defaultSources.contains(selectedSource) ? selectedSource.name : "custom"
            stat(page: .blockchainSettingsEvm, event: .switchEvmSource(chainUid: blockchain.uid, name: statName))
        }
    }
}
