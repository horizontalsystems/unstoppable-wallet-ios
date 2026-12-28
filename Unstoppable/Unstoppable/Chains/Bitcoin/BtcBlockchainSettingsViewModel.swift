import Combine
import MarketKit
import WalletBitcoin
import WalletCore

class BtcBlockchainSettingsViewModel: ObservableObject {
    private let service: BitcoinRestoreSettingsService

    let blockchain: Blockchain
    let restoreModes: [BtcRestoreMode]
    let currentRestoreMode: BtcRestoreMode

    @Published var selectedRestoreMode: BtcRestoreMode {
        didSet {
            saveEnabled = selectedRestoreMode != currentRestoreMode
        }
    }

    @Published var saveEnabled = false

    init(blockchain: Blockchain, service: BitcoinRestoreSettingsService) {
        self.blockchain = blockchain
        self.service = service

        restoreModes = service.supportedModes(blockchainType: blockchain.type)
        currentRestoreMode = service.restoreMode(blockchainType: blockchain.type)
        selectedRestoreMode = currentRestoreMode
    }
}

extension BtcBlockchainSettingsViewModel {
    func save() {
        service.save(restoreMode: selectedRestoreMode, blockchainType: blockchain.type)
        stat(page: .blockchainSettingsBtc, event: .switchBtcSource(chainUid: blockchain.uid, type: selectedRestoreMode))
    }
}
