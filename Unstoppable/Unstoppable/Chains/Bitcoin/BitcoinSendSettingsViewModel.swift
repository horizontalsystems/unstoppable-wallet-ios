import Combine
import Foundation
import WalletBitcoin
import WalletCore

class BitcoinSendSettingsViewModel: ObservableObject {
    private var cancellables = Set<AnyCancellable>()

    let service: BitcoinSendSettingsService

    @Published var sortMode: TransactionDataSortMode {
        didSet {
            service.sortMode = sortMode
        }
    }

    @Published var rbfEnabled: Bool {
        didSet {
            service.rbfEnabled = rbfEnabled
        }
    }

    var rbfAllowed: Bool {
        service.rbfAllowed
    }

    @Published var lockTimeInterval: BitcoinLockTimeInterval? {
        didSet {
            service.lockTimeInterval = lockTimeInterval
        }
    }

    @Published var resetEnabled: Bool

    @Published var utxos: String = ""

    init(service: BitcoinSendSettingsService) {
        self.service = service

        sortMode = service.sortMode
        rbfEnabled = service.rbfEnabled
        lockTimeInterval = service.lockTimeInterval
        resetEnabled = service.settingsModified

        service.settingsModifiedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.resetEnabled = $0 }
            .store(in: &cancellables)

        service.balancePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncUtxos() }
            .store(in: &cancellables)

        syncUtxos()
    }

    private func syncUtxos() {
        guard let selectedIds = service.selectedIds else {
            utxos = "send.unspent_outputs.auto".localized
            return
        }

        utxos = [selectedIds.count.description, service.utxos.count.description].joined(separator: " / ")
    }
}

extension BitcoinSendSettingsViewModel {
    var coinCode: String {
        service.token.coin.code
    }

    var lockTimeSupported: Bool {
        service.lockTimeSupported
    }

    var lockTimeIntervalTitle: String {
        lockTimeInterval?.title ?? "send.hodler_locktime_off".localized
    }

    func reset() {
        sortMode = service.defaultSortMode
        rbfEnabled = service.defaultRbfEnabled
        lockTimeInterval = nil
        service.select(ids: nil)
        resetEnabled = service.settingsModified
    }
}
