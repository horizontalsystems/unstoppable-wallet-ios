import SwiftUI

/// Send for one wallet: Enter Address first, then the Send screen with that recipient.
struct PreSendViewWrapper: View {
    let wallet: Wallet
    @Binding var isPresented: Bool

    @State private var path = NavigationPath()

    var body: some View {
        ThemeNavigationStack(path: $path) {
            SendAddressView(wallet: wallet, buttonTitle: "send.next_button".localized, walletsPurpose: .send) { resolvedAddress in
                path.append(Route.preSend(resolvedAddress))
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case let .preSend(resolvedAddress):
                    PreSendView(wallet: wallet, predefinedAddress: resolvedAddress, path: $path, isPresented: $isPresented)
                        .toolbarRole(.editor)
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
                    }
                }
            }
        }
    }
}

private extension PreSendViewWrapper {
    enum Route: Hashable {
        case preSend(ResolvedAddress)
    }
}
