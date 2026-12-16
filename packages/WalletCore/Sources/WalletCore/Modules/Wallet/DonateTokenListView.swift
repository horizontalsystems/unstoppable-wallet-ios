import SwiftUI

struct DonateTokenListView: View {
    @StateObject private var viewModel: SendTokenListViewModel

    @State private var path = NavigationPath()

    @Binding var isPresented: Bool
    @State var addressesPresented = false

    init(isPresented: Binding<Bool>) {
        _viewModel = .init(wrappedValue: SendTokenListViewModel(options: .init()))
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ThemeView {
                VStack(spacing: 0) {
                    ThemeList(bottomSpacing: .margin16) {
                        VStack(spacing: .margin24) {
                            Text("donate.support.description".localized)
                                .textHeadline2()
                                .multilineTextAlignment(.center)
                            ThemeImage("heart_filled", size: .iconSize24, colorStyle: .brand)
                            ThemeButton(text: "donate.list.get_address".localized, style: .secondary) {
                                addressesPresented = true
                            }
                            Text("donate.support.bottom_description".localized).textSubhead2()
                        }
                        .padding(.vertical, .margin24)
                        .padding(.horizontal, .margin32)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)

                        let items = viewModel.items

                        ListForEach(items) { item in
                            WalletListItemView(item: item, balancePrimaryValue: viewModel.balancePrimaryValue, balanceHidden: viewModel.balanceHidden, amountRounding: viewModel.amountRounding, subtitleMode: .coinName, isReachable: viewModel.isReachable) {
                                guard let address = ProductDefaults.current.donationAddresses.first(where: { $0.key == item.wallet.token.blockchainType })?.value else {
                                    return
                                }

                                path.append(DestinationData(wallet: item.wallet, address: address))
                                stat(page: .sendTokenList, event: .openSend(token: item.wallet.token))
                            } failedAction: {
                                Coordinator.shared.presentBalanceError(wallet: item.wallet, state: item.state)
                            }
                        }
                    }
                }
            }
            .navigationTitle("donate.list.title".localized)
            .navigationDestination(isPresented: $addressesPresented) {
                DonateAddressesView()
            }
            .navigationDestination(for: DestinationData.self) { data in
                DonatePreSendView(wallet: data.wallet, address: data.address, path: $path, isPresented: $isPresented)
                    .toolbarRole(.editor)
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

extension DonateTokenListView {
    struct DestinationData: Hashable {
        let wallet: Wallet
        let address: String
    }
}

/// The Send screen for a donation: owns its form, whose recipient is the fixed donation address, so it has no
/// recipient row
private struct DonatePreSendView: View {
    @StateObject private var viewModel: PreSendTabsViewModel

    @Binding var path: NavigationPath
    @Binding var isPresented: Bool

    init(wallet: Wallet, address: String, path: Binding<NavigationPath>, isPresented: Binding<Bool>) {
        _viewModel = StateObject(wrappedValue: PreSendTabsViewModel(
            wallet: wallet,
            predefinedAddress: ResolvedAddress(address: address, issueTypes: []),
            amount: nil,
            memo: nil,
            destinationTag: nil
        ))
        _path = path
        _isPresented = isPresented
    }

    var body: some View {
        PreSendView(viewModel: viewModel, recipientRow: .hidden, path: $path, isPresented: $isPresented)
    }
}
