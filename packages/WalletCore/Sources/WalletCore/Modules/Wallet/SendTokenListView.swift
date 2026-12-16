import MarketKit
import SwiftUI

struct SendTokenListView: View {
    @StateObject private var viewModel: SendTokenListViewModel

    @State private var path = NavigationPath()
    @State private var searchText = ""
    @State private var blockchainFilter: SendTokenListViewModel.BlockchainFilter? = .all
    /// The Send form kept across the trips back to Enter Address (`PreSendFromAddressView`), for the token picked last
    @State private var preSendViewModel: PreSendTabsViewModel?

    @Binding var isPresented: Bool

    private let onPrepare: ((Wallet) async throws -> SendTokenListViewModel.SendOptions)?

    init(options: SendTokenListViewModel.SendOptions = .init(), isPresented: Binding<Bool>, onPrepare: ((Wallet) async throws -> SendTokenListViewModel.SendOptions)? = nil) {
        _viewModel = .init(wrappedValue: SendTokenListViewModel(options: options))
        _isPresented = isPresented
        self.onPrepare = onPrepare
    }

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ThemeView(style: .list) {
                WalletPickerView(
                    viewModel: viewModel,
                    searchText: $searchText,
                    blockchainFilter: $blockchainFilter,
                    onSelect: { wallet in
                        select(wallet: wallet)
                    },
                    onFailed: { wallet, state in
                        Coordinator.shared.presentBalanceError(wallet: wallet, state: state)
                    }
                )
                .navigationTitle("send.send".localized)
                .searchBar(text: $searchText, prompt: "placeholder.search".localized, isActive: !viewModel.noTokens)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case let .address(wallet, options):
                        SendAddressView(wallet: wallet, address: options.address, buttonTitle: "send.next_button".localized, walletsPurpose: .send, addressUpdates: PreSendFromAddressView.addressUpdates(kept: preSendViewModel)) { resolvedAddress in
                            PreSendFromAddressView.next(kept: $preSendViewModel, address: resolvedAddress) {
                                PreSendTabsViewModel(
                                    wallet: wallet,
                                    predefinedAddress: resolvedAddress,
                                    amount: options.amount?.humanReadable(decimals: wallet.token.decimals),
                                    memo: options.memo,
                                    // The link's tag belongs to the link's address, not to one entered instead
                                    destinationTag: resolvedAddress.address == options.address ? options.destinationTag : nil
                                )
                            }

                            path.append(Route.preSend)
                        }
                        .toolbarRole(.editor)
                    case .preSend:
                        if let preSendViewModel {
                            PreSendFromAddressView(viewModel: preSendViewModel, path: $path, isPresented: $isPresented)
                        }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(action: {
                            isPresented = false
                        }) {
                            Image("close")
                        }
                        .accessibilityIdentifier(TestTags.sheetClose)
                    }
                }
            }
        }
    }

    private func select(wallet: Wallet) {
        stat(page: .sendTokenList, event: .openSend(token: wallet.token))
        // a token picked again starts a new form: only the trip back to Enter Address keeps the one entered
        preSendViewModel = nil

        guard let onPrepare else {
            path.append(route(wallet: wallet, options: viewModel.options))
            return
        }

        Task { @MainActor in
            guard let prepared = try? await onPrepare(wallet) else { return }
            path.append(route(wallet: wallet, options: prepared))
        }
    }

    /// Enter Address comes first, prefilled with the link's address when there is one
    private func route(wallet: Wallet, options: SendTokenListViewModel.SendOptions) -> Route {
        .address(wallet, options)
    }
}

extension SendTokenListView {
    enum Route: Hashable {
        case address(Wallet, SendTokenListViewModel.SendOptions)
        case preSend
    }
}
