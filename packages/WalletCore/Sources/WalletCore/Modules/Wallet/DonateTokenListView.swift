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
                PreSendView(
                    wallet: data.wallet,
                    predefinedAddress: ResolvedAddress(address: data.address, issueTypes: []),
                    addressVisible: false,
                    path: $path,
                    isPresented: $isPresented
                )
                .toolbarRole(.editor)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        isPresented = false
                    }) {
                        Image("close")
                    }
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
