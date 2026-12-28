import Combine
import Foundation
import WalletBitcoin
import WalletCore

class OutputSelectorViewModel2: ObservableObject {
    private var rateCancellable: AnyCancellable?

    @Published var outputsViewItems = [OutputViewItem]()
    @Published var selectedSet = Set<String>()

    @Published var availableBalanceCoinValue = ""
    @Published var availableBalanceFiatValue: String? = ""
    @Published var resetEnabled = true
    @Published var allSelected: Bool = true

    private let service: BitcoinSendSettingsService
    private var rate: Decimal?

    init(service: BitcoinSendSettingsService) {
        self.service = service

        rate = service.rate
        rateCancellable = service.ratePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] rate in
                self?.rate = rate
                self?.sync()
            }

        sync()
    }

    private func sync() {
        // create outputs viewItems
        let all = service.utxos.sorted { output, output2 in
            if output.timestamp > output2.timestamp {
                return true
            }
            if output.timestamp == output2.timestamp, output.outputIndex < output2.outputIndex {
                return true
            }
            return false
        }

        selectedSet = service.selectedIds ?? []

        outputsViewItems = all.map { viewItem(utxo: $0) }
        allSelected = all.count == selectedSet.count

        let appValue = AppValue(token: service.token, value: service.availableBalance)
        let currencyValue = rate.flatMap {
            CurrencyValue(currency: service.baseCurrency, value: appValue.value * $0)
        }

        availableBalanceCoinValue = appValue.formattedFull() ?? "n/a".localized
        availableBalanceFiatValue = currencyValue.flatMap(\.formattedFull)
    }

    private func viewItem(utxo: BitcoinUtxoItem) -> OutputViewItem {
        let appValue = AppValue(token: service.token, value: utxo.value)
        let currencyValue = rate.flatMap {
            CurrencyValue(currency: service.baseCurrency, value: appValue.value * $0)
        }

        return OutputViewItem(
            id: utxo.id,
            date: DateHelper.instance.formatShortDateOnly(date: Date(timeIntervalSince1970: TimeInterval(utxo.timestamp))),
            address: utxo.address?.shortened ?? "n/a".localized,
            coinValue: appValue.formattedFull() ?? "n/a".localized,
            fiatValue: currencyValue.flatMap(\.formattedFull)
        )
    }
}

extension OutputSelectorViewModel2 {
    func toggle(viewItem: OutputViewItem) {
        var ids = selectedSet

        if ids.contains(viewItem.id) {
            ids.remove(viewItem.id)
        } else {
            ids.insert(viewItem.id)
        }

        // nothing selected means the wallet picks the outputs itself
        service.select(ids: ids)

        sync()
    }

    func unselectAll() {
        service.select(ids: nil)
        sync()
    }

    func selectAll() {
        service.selectAll()
        sync()
    }

    func onTapDone() {}

    func reset() {
        service.select(ids: nil)
        resetEnabled = false
    }
}

extension OutputSelectorViewModel2 {
    struct ChangeViewItem: Equatable {
        let address: String
        let title: String
        let subtitle: String?
    }

    struct OutputViewItem: Hashable, Identifiable, Equatable {
        let id: String
        let date: String
        let address: String
        let coinValue: String
        let fiatValue: String?

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }
}
