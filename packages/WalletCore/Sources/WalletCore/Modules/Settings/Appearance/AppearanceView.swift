import Kingfisher
import SwiftUI

struct AppearanceView: View {
    @StateObject var viewModel = AppearanceViewModel()

    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollableThemeView {
            VStack(spacing: .margin24) {
                ListSection {
                    Cell(
                        middle: {
                            ThemeText("appearance.theme".localized, style: .headline2)
                        },
                        right: {
                            DropdownButton(text: title(themeMode: viewModel.themeMode), mode: .transparent) {
                                Coordinator.shared.present(type: .alert) { isPresented in
                                    OptionAlertView(
                                        title: "appearance.theme".localized,
                                        viewItems: viewModel.themeModes.map { .init(text: title(themeMode: $0), selected: viewModel.themeMode == $0) },
                                        onSelect: { index in
                                            viewModel.themeMode = viewModel.themeModes[index]
                                        },
                                        isPresented: isPresented
                                    )
                                }
                            }
                            .accessibilityIdentifier(TestTags.appearanceTheme)
                        }
                    )
                }

                ListSection {
                    Cell(
                        middle: {
                            ThemeText("settings.language".localized, style: .headline2)
                        },
                        right: {
                            HStack(spacing: .margin8) {
                                if let language = LanguageManager.shared.currentLanguageDisplayName {
                                    ThemeText(language, style: .subheadSB)
                                }

                                Image.disclosureIcon
                            }
                        },
                        action: {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                    )
                    .accessibilityIdentifier(TestTags.appearanceLanguage)

                    NavigationLink(destination: {
                        BaseCurrencySettingsModule.view()
                            .onFirstAppear {
                                stat(page: .appearance, event: .open(page: .baseCurrency))
                            }
                    }) {
                        Cell(
                            middle: {
                                ThemeText("settings.base_currency".localized, style: .headline2)
                            },
                            right: {
                                ThemeText(viewModel.baseCurrencyCode, style: .subheadSB).disclosure()
                            }
                        )
                    }
                    .buttonStyle(CellButtonStyle())
                    .accessibilityIdentifier(TestTags.appearanceBaseCurrency)
                }

                VStack(spacing: 0) {
                    ListSectionHeader(text: "appearance.markets_tab".localized, uppercased: false)
                    ListSection {
                        Cell(
                            middle: {
                                MultiText(title: "appearance.hide_markets".localized, subtitle: "appearance.hide_markets.description".localized)
                            },
                            right: {
                                ThemeToggle(isOn: $viewModel.hideMarkets.animation())
                            }
                        )

                        Cell(
                            middle: {
                                MultiText(title: "appearance.price_change".localized, subtitle: "appearance.price_change.description".localized)
                            },
                            right: {
                                DropdownButton(text: title(priceChangeMode: viewModel.priceChangeMode), mode: .transparent) {
                                    Coordinator.shared.present(type: .alert) { isPresented in
                                        OptionAlertView(
                                            title: "appearance.price_change".localized,
                                            viewItems: PriceChangeMode.allCases.map { .init(text: title(priceChangeMode: $0), selected: viewModel.priceChangeMode == $0) },
                                            onSelect: { index in
                                                viewModel.priceChangeMode = PriceChangeMode.allCases[index]
                                            },
                                            isPresented: isPresented
                                        )
                                    }
                                }
                                .accessibilityIdentifier(TestTags.appearancePriceChange)
                            }
                        )
                    }
                }

                if !viewModel.hideMarkets {
                    ListSection {
                        Cell(
                            middle: {
                                MultiText(title: "appearance.launch_screen".localized, subtitle: "appearance.launch_screen.description".localized)
                            },
                            right: {
                                DropdownButton(text: viewModel.launchScreen.title, mode: .transparent) {
                                    Coordinator.shared.present(type: .alert) { isPresented in
                                        OptionAlertView(
                                            title: "appearance.launch_screen".localized,
                                            viewItems: LaunchScreen.allCases.map { .init(text: $0.title, selected: viewModel.launchScreen == $0) },
                                            onSelect: { index in
                                                viewModel.launchScreen = LaunchScreen.allCases[index]
                                            },
                                            isPresented: isPresented
                                        )
                                    }
                                }
                                .accessibilityIdentifier(TestTags.appearanceLaunchScreen)
                            }
                        )
                    }
                }

                VStack(spacing: 0) {
                    ListSectionHeader(text: "appearance.balance_tab".localized, uppercased: false)

                    ListSection {
                        Cell(
                            middle: {
                                MultiText(title: "appearance.hide_buttons".localized, subtitle: "appearance.hide_buttons.description".localized)
                            },
                            right: {
                                ThemeToggle(isOn: $viewModel.hideBalanceButtons.animation())
                            }
                        )
                        Cell(
                            middle: {
                                MultiText(title: "appearance.amount_rounding".localized, subtitle: "appearance.amount_rounding.description".localized)
                            },
                            right: {
                                ThemeToggle(isOn: $viewModel.useAmountRounding.animation())
                            }
                        )
                        Cell(
                            middle: {
                                MultiText(title: "appearance.balance_value".localized, subtitle: "appearance.balance_value.description".localized)
                            },
                            right: {
                                DropdownButton(text: title(balancePrimaryValue: viewModel.balancePrimaryValue), mode: .transparent) {
                                    Coordinator.shared.present(type: .alert) { isPresented in
                                        OptionAlertView(
                                            title: "appearance.balance_value".localized,
                                            viewItems: BalancePrimaryValue.allCases.map { .init(text: title(balancePrimaryValue: $0), selected: viewModel.balancePrimaryValue == $0) },
                                            onSelect: { index in
                                                viewModel.balancePrimaryValue = BalancePrimaryValue.allCases[index]
                                            },
                                            isPresented: isPresented
                                        )
                                    }
                                }
                                .accessibilityIdentifier(TestTags.appearanceBalanceValue)
                            }
                        )
                    }
                }

                VStack(spacing: 0) {
                    ListSectionHeader(text: "appearance.send_screen".localized, uppercased: false)
                    ListSection {
                        Cell(
                            middle: {
                                MultiText(title: "appearance.show_recent_addresses".localized, subtitle: "appearance.show_recent_addresses.description".localized)
                            },
                            right: {
                                ThemeToggle(isOn: $viewModel.showRecentAddresses.animation())
                                    .accessibilityIdentifier(TestTags.appearanceShowRecentAddresses)
                            }
                        )
                    }
                }

                VStack(spacing: 0) {
                    ListSectionHeader(text: "appearance.app_icon".localized, uppercased: false)
                    ListSection {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: .margin16) {
                            ForEach(AppIconManager.allAppIcons, id: \.self) { appIcon in
                                Button(action: {
                                    viewModel.appIcon = appIcon
                                }) {
                                    VStack(spacing: .margin12) {
                                        Image(appIcon.imageName)
                                            .resizable()
                                            .scaledToFit()
                                            .clipShape(RoundedRectangle(cornerRadius: .cornerRadius12, style: .continuous))
                                            .frame(width: 60, height: 60)
                                        ThemeText(appIcon.title, style: .subhead, colorStyle: viewModel.appIcon == appIcon ? .brand : .primary)
                                            .frame(maxWidth: .infinity, alignment: .center)
                                    }
                                }
                            }
                        }
                        .padding(.margin16)
                    }
                }
            }
            .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
        }
        .navigationTitle("settings.appearance".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.canReset {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: {
                        withAnimation {
                            viewModel.reset()
                        }
                    }) {
                        Text("button.reset".localized)
                    }
                    .accessibilityIdentifier(TestTags.appearanceReset)
                }
            }
        }
    }

    func title(themeMode: ThemeMode) -> String {
        switch themeMode {
        case .system: return "appearance.theme.system".localized
        case .dark: return "appearance.theme.dark".localized
        case .light: return "appearance.theme.light".localized
        }
    }

    func title(balancePrimaryValue: BalancePrimaryValue) -> String {
        switch balancePrimaryValue {
        case .coin: return "appearance.balance_value.coin_fiat".localized
        case .currency: return "appearance.balance_value.fiat_coin".localized
        }
    }

    func title(priceChangeMode: PriceChangeMode) -> String {
        switch priceChangeMode {
        case .hour24: return "appearance.price_change.24h".localized
        case .day1: return "appearance.price_change.1d".localized
        }
    }
}
