import SwiftUI
import WalletCore

struct ZcashReceiveAddressSelectView: View {
    @StateObject var viewModel: ZcashReceiveAddressSelectViewModel

    private let wallet: Wallet
    private var onDismiss: (() -> Void)?

    @Binding var path: NavigationPath

    @Environment(\.presentationMode) private var presentationMode

    @State private var isRoot: Bool?

    init(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)? = nil) {
        self.wallet = wallet
        _path = path
        self.onDismiss = onDismiss

        _viewModel = StateObject(wrappedValue: ZcashReceiveAddressSelectViewModel(adapter: ZcashPlugin.shared.adapterManager.adapter(for: wallet) as? ZcashAdapter))
    }

    var body: some View {
        ThemeView(style: .list) {
            ThemeList {
                Section {
                    ListForEach(viewModel.viewItems) { viewItem in
                        cell(viewItem: viewItem)
                    }
                } header: {
                    ThemeText(String(localized: "deposit.zcash.header", bundle: .module), style: .subhead, colorStyle: .secondary)
                        .padding(.horizontal, .margin32)
                        .padding(.top, .margin12)
                        .padding(.bottom, .margin32)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.themeTyler)
                        .listRowInsets(EdgeInsets())
                }
            }
        }
        .navigationTitle(String(localized: "deposit.zcash.title", bundle: .module))
        .navigationDestination(for: ZcashReceiveAddressType.self, destination: { addressType in
            destinationView(for: addressType)
        })
        .onAppear {
            // Read the path here rather than in init: a binding captured by a parent's
            // navigationDestination closure can still hold the pre-push (empty) value in init.
            // Resolved once (nil until then), so pushing and popping the address page does not change it.
            if isRoot == nil {
                isRoot = path.isEmpty
            }
        }
        .toolbar {
            if isRoot == true {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        close()
                    }) {
                        Image("close")
                    }
                    .accessibilityIdentifier(TestTags.zcashReceiveAddressSelectClose)
                }
            }
        }
    }

    private func close() {
        if let onDismiss {
            onDismiss()
        } else {
            presentationMode.wrappedValue.dismiss()
        }
    }

    private func cell(viewItem: ZcashReceiveAddressSelectViewModel.ViewItem) -> some View {
        Cell(
            middle: {
                MultiText(title: viewItem.title, subtitle: viewItem.description)
            },
            right: {
                Image.disclosureIcon
            },
            action: {
                path.append(viewItem.addressType)
            }
        )
        .accessibilityIdentifier(viewItem.addressType.identifier)
    }

    private func destinationView(for addressType: ZcashReceiveAddressType) -> some View {
        Self.addressView(wallet: wallet, addressType: addressType, onDismiss: onDismiss)
    }

    @ViewBuilder
    static func addressView(wallet: Wallet, addressType: ZcashReceiveAddressType, onDismiss: (() -> Void)?) -> some View {
        let service = ZCashReceiveAddressService(wallet: wallet, addressType: addressType)
        let viewModel = BaseReceiveAddressViewModel(
            service: service,
            viewItemFactory: ZCashReceiveAddressViewItemFactory(addressType: addressType)
        )

        BaseReceiveAddressView(viewModel: viewModel, content: {}, onDismiss: onDismiss)
            .navigationBarTitleDisplayMode(.inline)
    }
}
