import Kingfisher
import MarketKit
import SwiftUI

struct EvmNetworkView: View {
    @StateObject private var viewModel: EvmNetworkViewModel
    @Binding private var isPresented: Bool

    init(blockchain: Blockchain, isPresented: Binding<Bool>) {
        _viewModel = .init(wrappedValue: EvmNetworkViewModel(blockchain: blockchain))
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: 32) {
                            ThemeText("evm_network.description".localized, style: .subhead)
                                .padding(.horizontal, 16)

                            if viewModel.autoSelectAvailable {
                                ListSection {
                                    Cell(
                                        middle: {
                                            MultiText(title: "evm_network.auto_select".localized, subtitle: "evm_network.auto_select.description".localized)
                                        },
                                        right: {
                                            ThemeToggle(isOn: $viewModel.autoSelectEnabled)
                                                .accessibilityIdentifier(TestTags.evmNetworkAutoSelect)
                                        }
                                    )
                                }
                            }

                            ListSection {
                                ForEach(viewModel.defaultSources) { source in
                                    cell(source: source)
                                }
                            }

                            if !viewModel.customSources.isEmpty {
                                VStack(spacing: 0) {
                                    ThemeText("evm_network.added".localized, style: .subheadSB, colorStyle: .secondary)
                                        .padding(.horizontal, 16)
                                        .padding(.bottom, 12)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    ListSection {
                                        ForEach(viewModel.customSources) { source in
                                            cell(source: source)
                                                .contextMenu {
                                                    Button {
                                                        viewModel.remove(syncSource: source)
                                                    } label: {
                                                        Label("button.delete".localized, image: "trash")
                                                    }
                                                }
                                                .tint(.themeLeah)
                                        }
                                    }
                                }
                            }

                            ListSection {
                                Cell(
                                    left: {
                                        ThemeImage("plus", size: 24)
                                    },
                                    middle: {
                                        ThemeText("evm_network.add_new".localized, style: .body)
                                    },
                                    action: {
                                        Coordinator.shared.present { isPresented in
                                            AddEvmSyncSourceView(blockchainType: viewModel.blockchain.type, isPresented: isPresented)
                                        }
                                        stat(page: .blockchainSettingsEvm, event: .openBlockchainSettingsEvmAdd(chainUid: viewModel.blockchain.type.uid))
                                    }
                                )
                                .accessibilityIdentifier(TestTags.evmNetworkAddNew)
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
                    .accessibilityIdentifier(TestTags.evmNetworkSave)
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
                    .accessibilityIdentifier(TestTags.evmNetworkClose)
                }
            }
        }
    }

    func cell(source: EvmSyncSource) -> some View {
        Cell(
            middle: {
                MultiText(title: source.name, subtitle: source.rpcSource.url.absoluteString)
            },
            right: {
                if !viewModel.autoSelectEnabled, source == viewModel.selectedSource {
                    Image.checkIcon
                }
            },
            action: {
                viewModel.select(source: source)
            }
        )
        .accessibilityIdentifier(TestTags.evmNetworkSource(source.rpcSource.url.absoluteString))
    }
}
