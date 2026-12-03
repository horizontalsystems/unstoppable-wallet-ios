import Kingfisher
import SwiftUI
import WalletCore

struct TonConnectConnectView: View {
    @StateObject private var viewModel: TonConnectConnectViewModel
    @Environment(\.presentationMode) private var presentationMode

    init(config: TonConnectConfig, returnDeepLink: String? = nil) {
        _viewModel = StateObject(wrappedValue: TonConnectConnectViewModel(config: config, returnDeepLink: returnDeepLink))
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: .margin24) {
                            HStack(spacing: .margin16) {
                                KFImage.url(viewModel.manifest.iconUrl)
                                    .resizable()
                                    .placeholder { RoundedRectangle(cornerRadius: .cornerRadius16).fill(Color.themeBlade) }
                                    .clipShape(RoundedRectangle(cornerRadius: .cornerRadius16))
                                    .frame(width: 72, height: 72)

                                Text(viewModel.manifest.name).themeHeadline1()
                            }

                            ListSection {
                                Cell(
                                    middle: { ThemeText(String(localized: "ton_connect.connect.url", bundle: .module), style: .subhead) },
                                    right: { ThemeText(viewModel.manifest.host, style: .subheadSB) }
                                )

                                if let account = viewModel.account {
                                    Cell(
                                        middle: { ThemeText(String(localized: "ton_connect.connect.wallet", bundle: .module), style: .subhead) },
                                        right: {
                                            DropdownButton(text: account.name, mode: .transparent) {
                                                Coordinator.shared.present(type: .alert) { isPresented in
                                                    OptionAlertView(
                                                        title: String(localized: "ton_connect.connect.wallet", bundle: .module),
                                                        viewItems: viewModel.eligibleAccounts.map { .init(text: $0.name, selected: viewModel.account == $0) },
                                                        onSelect: { index in
                                                            viewModel.account = viewModel.eligibleAccounts[index]
                                                        },
                                                        isPresented: isPresented
                                                    )
                                                }
                                            }
                                        }
                                    )
                                } else {
                                    Cell(
                                        middle: { ThemeText(String(localized: "ton_connect.connect.wallet", bundle: .module), style: .subhead) },
                                        right: { ThemeText(String(localized: "ton_connect.connect.no_eligible_wallets", bundle: .module), style: .subhead) }
                                    )
                                }
                            }

                            AlertCardView(.init(text: String(localized: "ton_connect.connect.warning", bundle: .module), type: .caution, style: .inline))
                        }
                        .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
                    }
                } bottomContent: {
                    VStack(spacing: .margin16) {
                        ThemeButton(text: String(localized: "ton_connect.connect.connect", bundle: .module)) {
                            viewModel.connect()
                        }
                        .disabled(viewModel.account == nil)

                        ThemeButton(text: String(localized: "ton_connect.connect.reject", bundle: .module), style: .secondary) {
                            viewModel.rejectConnection()
                            presentationMode.wrappedValue.dismiss()
                        }
                    }
                }
            }
            .onReceive(viewModel.finishPublisher) {
                presentationMode.wrappedValue.dismiss()

                if let deeplink = viewModel.returnDeepLink, let url = URL(string: deeplink), UIApplication.shared.canOpenURL(url) {
                    UIApplication.shared.open(url)
                }
            }
            .navigationTitle("TON Connect")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
