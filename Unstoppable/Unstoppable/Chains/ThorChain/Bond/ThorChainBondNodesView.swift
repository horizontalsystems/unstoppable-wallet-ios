import SwiftUI
import WalletCore
import WalletThorChain

/// The nodes listed on RUNEBond as open to bond providers.
struct ThorChainBondNodesView: View {
    @StateObject private var viewModel: ThorChainBondNodesViewModel
    @Binding private var path: NavigationPath

    init(service: ThorChainBondService, path: Binding<NavigationPath>) {
        _viewModel = StateObject(wrappedValue: ThorChainBondNodesViewModel(service: service))
        _path = path
    }

    var body: some View {
        ThemeView {
            ThorChainBondLoadView(
                state: viewModel.loadState,
                errorText: "thorchain.bond.nodes.error".localized,
                retryIdentifier: TestTags.thorchainBondNodesRetry,
                onRetry: { viewModel.onRetry() }
            ) {
                let viewItems = viewModel.viewItems

                ThorChainBondList(description: "thorchain.bond.nodes.description".localized) {
                    ForEach(viewItems, id: \.nodeAddress) { viewItem in
                        Cell(
                            left: {
                                IconView(url: viewItem.logoUrl, placeholderImage: "placeholder_circle", size: .iconSize32)
                            },
                            middle: {
                                MultiText(title: viewItem.title, subtitle: viewItem.subtitle)
                            },
                            right: {
                                Image.disclosureIcon
                            },
                            action: {
                                path.append(ThorChainBondRoute.node(nodeAddress: viewItem.nodeAddress))
                            }
                        )
                        .accessibilityIdentifier(TestTags.thorchainBondNodesItem(viewItem.nodeAddress))
                        .bondCardRow(first: viewItem.nodeAddress == viewItems.first?.nodeAddress, last: viewItem.nodeAddress == viewItems.last?.nodeAddress)
                    }
                }
            }
        }
        .navigationTitle("thorchain.bond.nodes.title".localized)
    }
}
