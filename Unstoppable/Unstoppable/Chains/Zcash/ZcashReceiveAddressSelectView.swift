import SwiftUI
import WalletCore
import WalletZcash

struct ZcashReceiveAddressSelectView: View {
    @StateObject var viewModel: ZcashReceiveAddressSelectViewModel

    private let wallet: Wallet
    private let plugin: ZcashPlugin
    private var onDismiss: (() -> Void)?

    @Binding var path: NavigationPath

    @Environment(\.presentationMode) private var presentationMode

    @State private var isRoot: Bool?

    init(wallet: Wallet, plugin: ZcashPlugin, path: Binding<NavigationPath>, onDismiss: (() -> Void)? = nil) {
        self.wallet = wallet
        self.plugin = plugin
        _path = path
        self.onDismiss = onDismiss

        _viewModel = StateObject(wrappedValue: ZcashReceiveAddressSelectViewModel(offer: plugin.receiveAddressOffer(wallet: wallet)))
    }

    var body: some View {
        ThemeView(style: .list) {
            ThemeList {
                Section {
                    ListForEach(viewModel.viewItems) { viewItem in
                        cell(viewItem: viewItem)
                    }
                } header: {
                    ThemeText("deposit.zcash.header".localized, style: .subhead, colorStyle: .secondary)
                        .padding(.horizontal, .margin32)
                        .padding(.top, .margin12)
                        .padding(.bottom, .margin32)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.themeTyler)
                        .listRowInsets(EdgeInsets())
                }
            }
        }
        .navigationTitle("deposit.zcash.title".localized)
        .navigationDestination(for: ZcashAddressKind.self, destination: { kind in
            destinationView(for: kind)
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
                path.append(viewItem.kind)
            }
        )
        .accessibilityIdentifier(viewItem.kind.identifier)
    }

    private func destinationView(for kind: ZcashAddressKind) -> some View {
        Self.addressView(wallet: wallet, plugin: plugin, kind: kind, onDismiss: onDismiss)
    }

    static func addressView(wallet: Wallet, plugin: ZcashPlugin, kind: ZcashAddressKind, onDismiss: (() -> Void)?) -> some View {
        BaseReceiveAddressView(viewModel: plugin.receiveAddressViewModel(wallet: wallet, kind: kind), content: {}, onDismiss: onDismiss)
            .navigationBarTitleDisplayMode(.inline)
    }
}
