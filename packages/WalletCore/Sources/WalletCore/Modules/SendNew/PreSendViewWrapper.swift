import SwiftUI

/// Send for one wallet: Enter Address first, then the Send screen with that recipient.
struct PreSendViewWrapper: View {
    let wallet: Wallet
    @Binding var isPresented: Bool

    @State private var path = NavigationPath()
    @State private var preSendViewModel: PreSendTabsViewModel?

    var body: some View {
        ThemeNavigationStack(path: $path) {
            SendAddressView(wallet: wallet, buttonTitle: "send.next_button".localized, walletsPurpose: .send, addressUpdates: PreSendFromAddressView.addressUpdates(kept: preSendViewModel)) { resolvedAddress in
                PreSendFromAddressView.next(kept: $preSendViewModel, address: resolvedAddress) {
                    PreSendTabsViewModel(wallet: wallet, predefinedAddress: resolvedAddress, amount: nil, memo: nil, destinationTag: nil)
                }

                path.append(Route.preSend)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .preSend:
                    if let preSendViewModel {
                        PreSendFromAddressView(viewModel: preSendViewModel, path: $path, isPresented: $isPresented)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if path.count == 0 {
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
}

private extension PreSendViewWrapper {
    enum Route: Hashable {
        case preSend
    }
}
