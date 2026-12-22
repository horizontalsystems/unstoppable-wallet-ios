import MarketKit
import SwiftUI
import WalletCore
import WalletThorChain

struct ThorChainNetworkView: View {
    @StateObject private var viewModel: ThorChainNetworkViewModel
    @Binding private var isPresented: Bool

    init(blockchain: Blockchain, endpointSelection: ThorChainEndpointSelection, isPresented: Binding<Bool>) {
        _viewModel = .init(wrappedValue: ThorChainNetworkViewModel(blockchain: blockchain, endpointSelection: endpointSelection))
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: 32) {
                            if viewModel.autoSelectAvailable {
                                ListSection {
                                    Cell(
                                        middle: {
                                            MultiText(title: "evm_network.auto_select".localized, subtitle: "evm_network.auto_select.description".localized)
                                        },
                                        right: {
                                            ThemeToggle(isOn: $viewModel.autoSelectEnabled)
                                                .accessibilityIdentifier(TestTags.thorchainNetworkAutoSelect)
                                        }
                                    )
                                }
                            }

                            ListSection {
                                ForEach(viewModel.endpointFamilies, id: \.id) { endpointFamily in
                                    Cell(
                                        middle: {
                                            MultiText(
                                                title: endpointFamily.id,
                                                subtitle: "\(endpointFamily.cosmosRestHost)\n\(endpointFamily.cometBftHost)"
                                            )
                                        },
                                        right: {
                                            if !viewModel.autoSelectEnabled, endpointFamily.id == viewModel.selectedEndpointFamilyId {
                                                Image.checkIcon
                                            }
                                        },
                                        action: {
                                            viewModel.select(familyId: endpointFamily.id)
                                        }
                                    )
                                    .accessibilityIdentifier(TestTags.thorchainNetworkEndpoint(endpointFamily.id))
                                }
                            }
                        }
                        .padding(EdgeInsets(top: 12, leading: 16, bottom: 32, trailing: 16))
                    }
                } bottomContent: {
                    ThemeButton(text: "button.save".localized) {
                        viewModel.save()
                        isPresented = false
                    }
                    .disabled(!viewModel.saveEnabled)
                    .accessibilityIdentifier(TestTags.thorchainNetworkSave)
                }
            }
            .navigationTitle(viewModel.blockchain.name)
            .toolbar {
                if #available(iOS 26, *) {
                    ToolbarItem(placement: .topBarTrailing) { BlockchainIcon(blockchainType: viewModel.blockchain.type) }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarTrailing) { BlockchainIcon(blockchainType: viewModel.blockchain.type) }
                }

                ToolbarItem(placement: .cancellationAction) {
                    Button(action: { isPresented = false }) {
                        Image("close")
                    }
                    .accessibilityIdentifier(TestTags.thorchainNetworkClose)
                }
            }
        }
    }
}
