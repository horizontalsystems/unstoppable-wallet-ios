import Kingfisher
import SwiftUI
import WalletCore

struct TonConnectListView: View {
    @StateObject private var viewModel = TonConnectListViewModel()

    var body: some View {
        ThemeView {
            BottomGradientWrapper {
                if viewModel.items.isEmpty {
                    PlaceholderViewNew(icon: "no_data", subtitle: String(localized: "ton_connect.list.no_connected_apps", bundle: .module))
                } else {
                    ScrollView {
                        VStack(spacing: .margin24) {
                            ForEach(viewModel.items) { item in
                                VStack(spacing: 0) {
                                    ListSectionHeader(text: item.account.name)
                                    ListSection {
                                        ForEach(item.apps) { app in
                                            Cell(
                                                left: {
                                                    KFImage.url(app.manifest.iconUrl)
                                                        .resizable()
                                                        .placeholder { RoundedRectangle(cornerRadius: .cornerRadius4).fill(Color.themeBlade) }
                                                        .clipShape(RoundedRectangle(cornerRadius: .cornerRadius4))
                                                        .frame(width: .iconSize32, height: .iconSize32)
                                                },
                                                middle: { MultiText(title: app.manifest.name, subtitle: app.manifest.host) },
                                                right: { Image.disclosureIcon },
                                                action: {
                                                    onClick(app: app)
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
                    }
                }
            } bottomContent: {
                ThemeButton(text: String(localized: "ton_connect.list.new_connection", bundle: .module)) {
                    Coordinator.shared.present { isPresented in
                        ScanQrView(reportAfterDismiss: true, isPresented: isPresented) { deeplink in
                            viewModel.handle(deeplink: deeplink)
                        }
                        .ignoresSafeArea()
                    }
                }
            }
        }
        .onReceive(viewModel.openCreateConnectionPublisher) { config in
            Coordinator.shared.present { _ in
                TonConnectConnectView(config: config)
            }
        }
        .navigationTitle("TON Connect")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func onClick(app: TonConnectApp) {
        Coordinator.shared.present(type: .bottomSheet) { _ in
            BottomSheetView(
                items: [
                    .title(icon: ThemeImage.trash, title: String(localized: "ton_connect.list.disconnect_app", bundle: .module)),
                    .text(text: String(localized: "ton_connect.list.disconnect_app.description \(app.manifest.name)", bundle: .module)),
                    .buttonGroup(.init(buttons: [
                        .init(style: .secondary, title: String(localized: "ton_connect.list.disconnect_app.disconnect", bundle: .module)) {
                            viewModel.disconnect(app: app)
//                                                                tonConnectApp = nil
                        },
                    ])),
                ]
            )
        }
    }
}
