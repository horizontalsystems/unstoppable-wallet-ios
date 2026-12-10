import SwiftUI

public struct UsedAddressesView: View {
    let coinName: String
    let title: String
    let description: String
    let hasChangeAddresses: Bool
    let usedAddresses: [HDReceiveAddressViewModel.AddressChain: [UsedAddress]]
    private let chains: [HDReceiveAddressViewModel.AddressChain]
    var onDismiss: (() -> Void)?

    public init(
        coinName: String, title: String, description: String, hasChangeAddresses: Bool, usedAddresses: [HDReceiveAddressViewModel.AddressChain: [UsedAddress]],
        onDismiss: (() -> Void)? = nil
    ) {
        self.coinName = coinName
        self.title = title
        self.description = description
        self.hasChangeAddresses = hasChangeAddresses
        self.usedAddresses = usedAddresses
        chains = usedAddresses.keys.sorted()
        self.onDismiss = onDismiss
    }

    @State private var currentChain: HDReceiveAddressViewModel.AddressChain = .external

    @Environment(\.presentationMode) private var presentationMode

    public var body: some View {
        ThemeView {
            VStack(spacing: 0) {
                ThemeText(description, style: .subhead)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: .margin12, leading: .margin32, bottom: .margin12, trailing: .margin32))

                if hasChangeAddresses {
                    FolderTabHeaderView(items: chains, currentItem: $currentChain) { chain in
                        FolderTabHeaderView.Tab(
                            title: chain.title,
                            accessibilityIdentifier: TestTags.usedAddressesTab(chain.testTag)
                        )
                    }
                }

                FolderTabContentView(items: chains, currentItem: currentChain) { chain in
                    addressList(addresses: usedAddresses[chain] ?? [])
                }
                .background(Color.themeLawrence.ignoresSafeArea(edges: .bottom))
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action: {
                    if let onDismiss {
                        onDismiss()
                    } else {
                        presentationMode.wrappedValue.dismiss()
                    }
                }) {
                    Image("check")
                }
            }
        }
    }

    private func addressList(addresses: [UsedAddress]) -> some View {
        ThemeList(addresses, showsTopDivider: false) { address in
            Cell(
                left: {
                    ThemeText("\(address.index)", style: .subhead)
                        .frame(width: width(index: addresses.last?.index ?? 0 + 1), alignment: .leading)
                },
                middle: {
                    VStack(alignment: .leading, spacing: .margin4) {
                        ThemeText(address.address, style: .subhead, colorStyle: .primary)

                        if let transactionsCount = address.transactionsCount {
                            ThemeText("deposit.subaddresses.transactions_count".localized("\(transactionsCount)"), style: .captionSB)
                        }
                    }
                },
                right: {
                    HStack(spacing: .margin8) {
                        if let explorerUrl = address.explorerUrl {
                            IconButton(icon: "globe", style: .secondary, size: .small) {
                                Coordinator.shared.present(url: explorerUrl)
                            }
                        }

                        IconButton(icon: "copy", style: .secondary, size: .small) {
                            CopyHelper.copyAndNotify(value: address.address)
                        }
                    }
                }
            )
        }
    }

    private func width(index: Int) -> CGFloat {
        let count = index.description.count
        let maxValue = String(repeating: "9", count: count)
        return maxValue.size(containerWidth: .greatestFiniteMagnitude, font: .subhead1).width
    }
}
