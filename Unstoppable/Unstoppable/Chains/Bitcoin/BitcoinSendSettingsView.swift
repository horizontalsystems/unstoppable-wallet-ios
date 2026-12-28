import Foundation
import SwiftUI
import WalletBitcoin
import WalletCore

struct BitcoinSendSettingsView: View {
    @StateObject var viewModel: BitcoinSendSettingsViewModel
    var onChangeSettings: () -> Void

    @State private var path = NavigationPath()

    @Environment(\.presentationMode) private var presentationMode

    init(service: BitcoinSendSettingsService, onChangeSettings: @escaping () -> Void) {
        _viewModel = .init(wrappedValue: BitcoinSendSettingsViewModel(service: service))
        self.onChangeSettings = onChangeSettings
    }

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ScrollableThemeView {
                VStack(spacing: .margin32) {
                    VStack(spacing: 0) {
                        ListSection {
                            disclosureRow(
                                title: "send.unspent_outputs".localized,
                                subtitle: "send.unspent_outputs.description".localized,
                                value: viewModel.utxos,
                                action: {
                                    path.append(Route.outputSelector)
                                }
                            )

                            dropdownRow(
                                title: "fee_settings.inputs_outputs".localized,
                                subtitle: "fee_settings.inputs_outputs.description".localized,
                                value: viewModel.sortMode.title,
                                action: {
                                    Coordinator.shared.present(type: .alert) { isPresented in
                                        OptionAlertView(
                                            title: "fee_settings.inputs_outputs".localized,
                                            viewItems: TransactionDataSortMode.allCases.map { .init(text: $0.title, selected: viewModel.sortMode == $0) },
                                            onSelect: { index in
                                                viewModel.sortMode = TransactionDataSortMode.allCases[index]
                                            },
                                            isPresented: isPresented
                                        )
                                    }
                                }
                            )

                            if viewModel.lockTimeSupported {
                                dropdownRow(
                                    title: "fee_settings.time_lock".localized,
                                    subtitle: timeLockSubtitle,
                                    value: viewModel.lockTimeIntervalTitle,
                                    action: {
                                        Coordinator.shared.present(type: .alert) { isPresented in
                                            OptionAlertView(
                                                title: "fee_settings.time_lock".localized,
                                                viewItems: [.init(text: "send.hodler_locktime_off".localized, selected: viewModel.lockTimeInterval == nil)] +
                                                    BitcoinLockTimeInterval.allCases.map {
                                                        AlertViewItem(text: $0.title, selected: viewModel.lockTimeInterval == $0)
                                                    },
                                                onSelect: { index in
                                                    switch index {
                                                    case 0: viewModel.lockTimeInterval = nil
                                                    default: viewModel.lockTimeInterval = BitcoinLockTimeInterval.allCases[index - 1]
                                                    }
                                                },
                                                isPresented: isPresented
                                            )
                                        }
                                    }
                                )
                            }

                            if viewModel.rbfAllowed {
                                row(
                                    title: "fee_settings.replace_by_fee".localized,
                                    subtitle: "fee_settings.replace_by_fee.description".localized,
                                    isOn: $viewModel.rbfEnabled
                                )
                            }
                        }
                    }
                }
                .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
            }
            .navigationTitle("fee_settings".localized)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .outputSelector:
                    OutputSelectorView2(service: viewModel.service)
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        viewModel.reset()
                    }) {
                        Image("reset")
                    }
                    .disabled(!viewModel.resetEnabled)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: {
                        onChangeSettings()
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Image("check")
                    }
                    .modifier(ConfirmationButtonStyle())
                }
            }
        }
    }

    private var timeLockSubtitle: AttibutedComponentText {
        let description = AttributedString("fee_settings.time_lock.description".localized + " ")
        var warning = AttributedString("fee_settings.time_lock.not_applied".localized)
        warning.foregroundColor = Color.themeJacob

        return AttibutedComponentText(text: description + warning)
    }

    private func dropdownRow(title: String, subtitle: CustomStringConvertible, value: String, action: @escaping () -> Void) -> some View {
        Cell(
            middle: {
                MultiText(title: title, subtitle: subtitle)
            },
            right: {
                DropdownButton(text: value, mode: .transparent, action: action)
            }
        )
    }

    private func disclosureRow(title: String, subtitle: CustomStringConvertible, value: String, action: @escaping () -> Void) -> some View {
        Cell(
            middle: {
                MultiText(title: title, subtitle: subtitle)
            },
            right: {
                ThemeText(value, style: .subheadSB).disclosure()
            },
            action: action
        )
    }

    private func row(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        Cell(
            middle: {
                MultiText(title: title, subtitle: subtitle)
            },
            right: {
                ThemeToggle(isOn: isOn)
            }
        )
    }
}

extension BitcoinSendSettingsView {
    private enum Route: Hashable {
        case outputSelector
    }
}
