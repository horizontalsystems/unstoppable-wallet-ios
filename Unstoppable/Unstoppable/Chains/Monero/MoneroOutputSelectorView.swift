import Combine
import Foundation
import MarketKit
import SwiftUI
import WalletCore
import WalletMonero

struct MoneroOutputSelectorView: View {
    @StateObject var viewModel: MoneroOutputSelectorViewModel

    init(service: MoneroSendSettingsService) {
        _viewModel = StateObject(wrappedValue: MoneroOutputSelectorViewModel(service: service))
    }

    var body: some View {
        ThemeView {
            VStack {
                ListSection {
                    Cell(
                        middle: { ThemeText("send.available_balance".localized, style: .subhead) },
                        right: {
                            RightMultiText(subtitleSB: viewModel.availableBalanceCoinValue, subtitle: viewModel.availableBalanceFiatValue)
                        }
                    )
                }
                .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin12, trailing: .margin16))

                ScrollView {
                    ListSection {
                        ForEach(viewModel.outputsViewItems) { viewItem in
                            output(viewItem: viewItem)
                        }
                    }
                    .themeListStyle(.transparent)
                }

                HorizontalDivider(color: .themeBlade, height: .heightOneDp)

                HStack {
                    ThemeButton(text: "send.unselect_all".localized, mode: .transparent, size: .small) {
                        viewModel.unselectAll()
                    }
                    .disabled(viewModel.selectedSet.isEmpty)

                    Spacer()

                    ThemeButton(text: "send.select_all".localized, mode: .transparent, size: .small) {
                        viewModel.selectAll()
                    }
                    .disabled(viewModel.allSelected)
                }
                .padding(.horizontal, .margin16)
                .padding(.top, .margin12)
                .padding(.bottom, CGFloat(43))
            }
        }
        .navigationTitle("send.unspent_outputs".localized)
        .navigationBarTitleDisplayMode(.inline)
    }

    func output(viewItem: MoneroOutputSelectorViewModel.OutputViewItem) -> some View {
        Cell(
            left: { CheckBoxView(checked: viewModel.selectedSet.contains(viewItem.id)) },
            middle: { MultiText(title: viewItem.date, subtitle: viewItem.address) },
            right: { RightMultiText(title: viewItem.coinValue, subtitle: viewItem.fiatValue) },
            action: {
                viewModel.toggle(viewItem: viewItem)
            }
        )
    }
}

@MainActor
final class MoneroOutputSelectorViewModel: ObservableObject {
    private var rateCancellable: AnyCancellable?
    private var balanceCancellable: AnyCancellable?

    @Published private(set) var outputsViewItems = [OutputViewItem]()
    @Published private(set) var selectedSet = Set<String>()

    @Published private(set) var availableBalanceCoinValue = ""
    @Published private(set) var availableBalanceFiatValue: String? = ""
    @Published private(set) var allSelected: Bool = true

    private let service: MoneroSendSettingsService
    private var rate: Decimal?

    init(service: MoneroSendSettingsService) {
        self.service = service

        rate = service.rate
        rateCancellable = service.ratePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] rate in
                self?.rate = rate
                self?.sync()
            }

        // Outputs load on a background queue; refresh the list when they (or the balance) change
        balanceCancellable = service.balancePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.sync()
            }

        sync()
    }

    private func sync() {
        let all = service.outputs.sorted { output, output2 in
            let timestamp = output.timestamp ?? 0
            let timestamp2 = output2.timestamp ?? 0

            if timestamp > timestamp2 {
                return true
            }
            if timestamp == timestamp2, output.amount > output2.amount {
                return true
            }
            return false
        }

        selectedSet = service.selectedIds ?? []

        outputsViewItems = all.map { viewItem(output: $0) }
        allSelected = all.count == selectedSet.count

        let appValue = AppValue(token: service.token, value: service.availableBalance)
        let currencyValue = rate.flatMap {
            CurrencyValue(currency: service.baseCurrency, value: appValue.value * $0)
        }

        availableBalanceCoinValue = appValue.formattedFull() ?? "n/a".localized
        availableBalanceFiatValue = currencyValue.flatMap(\.formattedFull)
    }

    private func viewItem(output: MoneroOutputItem) -> OutputViewItem {
        let appValue = AppValue(token: service.token, value: output.amount)
        let currencyValue = rate.flatMap {
            CurrencyValue(currency: service.baseCurrency, value: appValue.value * $0)
        }

        let date = output.timestamp.map {
            DateHelper.instance.formatShortDateOnly(date: Date(timeIntervalSince1970: TimeInterval($0)))
        }

        return OutputViewItem(
            keyImage: output.id,
            date: date ?? "n/a".localized,
            address: output.subaddress?.shortened ?? "n/a".localized,
            coinValue: appValue.formattedFull() ?? "n/a".localized,
            fiatValue: currencyValue.flatMap(\.formattedFull)
        )
    }
}

extension MoneroOutputSelectorViewModel {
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
        service.select(ids: Set(service.outputs.map(\.id)))
        sync()
    }
}

extension MoneroOutputSelectorViewModel {
    struct OutputViewItem: Hashable, Identifiable, Equatable {
        let keyImage: String
        let date: String
        let address: String
        let coinValue: String
        let fiatValue: String?

        var id: String {
            keyImage
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(keyImage)
        }
    }
}
