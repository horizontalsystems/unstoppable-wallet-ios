import Kingfisher
import MarketKit
import SwiftUI

struct ManageWalletListView: View {
    @ObservedObject var viewModel: ManageWalletsViewModel
    let items: [ManageWalletsViewModel.Item]
    /// False for the outgoing layer of a chain switch, which keeps its scroll position while it fades out
    let isCurrent: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ThemeList {
                ListForEachIdentifiable(items, showsTopDivider: false) { item in
                    view(item: item, forceToggleOn: nil)
                }
            }
            .onChange(of: viewModel.filter) { _ in scrollToTop(proxy: proxy) }
            .onChange(of: viewModel.blockchainFilterIndex) { _ in scrollToTop(proxy: proxy) }
        }
    }

    private func scrollToTop(proxy: ScrollViewProxy) {
        guard isCurrent else {
            return
        }

        withAnimation { proxy.scrollTo(THEME_LIST_TOP_VIEW_ID) }
    }

    private func view(item: ManageWalletsViewModel.Item, forceToggleOn _: Bool? = nil) -> some View {
        Cell(
            left: {
                CoinIconView(token: item.token)
            },
            middle: {
                MultiText(title: item.token.coin.code, badge: item.token.badge, subtitle: item.token.coin.name)
            },
            right: {
                HStack(spacing: .margin12) {
                    if item.hasInfo {
                        ThemeImage("info_filled", size: .iconSize20)
                            .tappablePadding(.margin12) {
                                showInfo(item: item)
                            }
                            .accessibilityElement()
                            .accessibilityLabel("button.info".localized)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier(TestTags.manageCoinsInfo(item.token.coin.code, item.token.blockchainType.uid))
                    }

                    // the item carries its state, so a layer's list snapshot keeps its toggles while it fades out
                    ThemeToggle(isOn: Binding(get: {
                        item.isEnabled
                    }, set: { isEnabled in
                        viewModel.toggle(item: item, enabled: isEnabled)
                    }).animation())
                        .accessibilityIdentifier(TestTags.manageCoin(item.token.coin.code, item.token.blockchainType.uid))
                }
            }
        )
    }

    private func showInfo(item: ManageWalletsViewModel.Item) {
        guard let infoItem = viewModel.showInfo(item: item) else {
            return
        }

        switch infoItem.type {
        case .derivation, .bitcoinCashCoinType: showDescription(coin: infoItem.token.coin, type: infoItem.type)
        case let .birthdayHeight(height): showBirthdayHeight(coin: infoItem.token.coin, height: height)
        case let .contractAddress(value, explorerUrl): showContract(token: infoItem.token, value: value, explorerUrl: explorerUrl)
        }
    }

    private func showDescription(coin: Coin, type: ManageWalletsTokenInfoProvider.InfoType) {
        let text: String
        switch type {
        case .derivation:
            text = "manage_wallets.derivation_description".localized(coin.name, AppConfig.appName, coin.name)
        case .bitcoinCashCoinType:
            text = "manage_wallets.bitcoin_cash_coin_type_description".localized(AppConfig.appName)
        default:
            return
        }

        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(items: [
                .title(icon: ComponentImage(url: coin.imageUrl), title: coin.code),
                .footer(text: text),
                .buttonGroup(.init(buttons: [
                    .init(style: .secondary, title: "button.close".localized) {
                        isPresented.wrappedValue = false
                    },
                ])),
            ])
        }
    }

    private func showBirthdayHeight(coin: Coin, height: Int) {
        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(items: [
                .title(icon: ComponentImage(url: coin.imageUrl), title: coin.code),
                .list(items: [
                    .init(title: "birthday_height.title".localized, value: ComponentCopyableValue(height.description)),
                ]),
                .buttonGroup(.init(buttons: [
                    .init(style: .secondary, title: "button.close".localized) {
                        isPresented.wrappedValue = false
                    },
                ])),
            ])
        }
    }

    private func showContract(token: Token, value: String, explorerUrl: String?) {
        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(items: [
                .title(icon: ComponentImage(coin: token.coin), title: token.coin.code),
                .customList(views: [
                    AnyView(contractRow(token: token, value: value, explorerUrl: explorerUrl)),
                ]),
                .buttonGroup(.init(buttons: [
                    .init(style: .secondary, title: "button.close".localized) {
                        isPresented.wrappedValue = false
                    },
                ])),
            ])
        }
    }

    private func contractRow(token: Token, value: String, explorerUrl: String?) -> some View {
        Cell(
            left: {
                BlockchainIcon(blockchainType: token.blockchain.type)
            },
            middle: {
                MiddleTextIcon(text: value)
            },
            right: {
                if let explorerUrl {
                    IconButton(icon: "globe", style: .secondary, size: .small) {
                        open(url: explorerUrl, statPage: .manageWallets)
                    }
                }
            }
        )
    }

    private func open(url: String, statPage: StatPage) {
        guard let url = URL(string: url) else {
            return
        }

        Coordinator.shared.present(url: url)

        stat(page: .info, event: .open(page: statPage))
    }
}
