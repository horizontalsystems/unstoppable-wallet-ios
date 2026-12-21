import MarketKit
import MoneroKit
import SwiftUI
import WalletCore

struct MoneroFeeSettingsView: View {
    @StateObject private var viewModel: MoneroFeeSettingsViewModel
    private var feeToken: Token
    private let currency: Currency
    private let feeTokenRate: Decimal?
    private var helper = FeeSettingsViewHelper()

    @Environment(\.presentationMode) private var presentationMode

    init(service: MoneroTransactionService, amount: MoneroSendAmount, address: String, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) {
        _viewModel = .init(wrappedValue: MoneroFeeSettingsViewModel(service: service, amount: amount, address: address))
        self.feeToken = feeToken
        self.currency = currency
        self.feeTokenRate = feeTokenRate
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: .margin24) {
                            ListSection {
                                helper.row(
                                    title: "fee_settings.network_fee".localized,
                                    feeValue: viewModel.feeLoading ? .spinner : helper.feeAmount(
                                        fee: viewModel.fee,
                                        feeToken: feeToken,
                                        currency: currency,
                                        feeTokenRate: feeTokenRate
                                    ),
                                    infoDescription: .init(title: "fee_settings.network_fee".localized, description: "fee_settings.network_fee.info".localized)
                                )
                                .frame(minHeight: 68)
                            }

                            ListSection {
                                Cell(
                                    middle: {
                                        MiddleTextIcon(text: String(localized: "monero.priority", bundle: .module))
                                    },
                                    right: {
                                        DropdownButton(text: viewModel.priority.description, mode: .transparent) {
                                            Coordinator.shared.present(type: .alert) { isPresented in
                                                OptionAlertView(
                                                    title: String(localized: "monero.priority", bundle: .module),
                                                    viewItems: MoneroKit.SendPriority.allCases.map {
                                                        AlertViewItem(text: $0.description, selected: $0 == viewModel.priority)
                                                    },
                                                    onSelect: { viewModel.priority = MoneroKit.SendPriority.allCases[$0] },
                                                    isPresented: isPresented
                                                )
                                            }
                                        }
                                    }
                                )
                            }
                        }
                        .padding(EdgeInsets(top: 16, leading: 16, bottom: 32, trailing: 16))
                    }
                } bottomContent: {
                    ThemeButton(text: "button.apply".localized) {
                        viewModel.apply()
                        presentationMode.wrappedValue.dismiss()
                    }
                    .disabled(!viewModel.applyEnabled)
                }
            }
            .navigationTitle("fee_settings.title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: {
                        viewModel.onReset()
                    }) {
                        Image("reset")
                    }
                    .disabled(!viewModel.resetEnabled)
                }

                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Image("close")
                    }
                }
            }
        }
    }
}
