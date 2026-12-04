import Kingfisher
import MarketKit
import SwiftUI
import WalletCore

struct ZanoNetworkView: View {
    @StateObject private var viewModel: ZanoNetworkViewModel
    @Binding private var isPresented: Bool

    init(blockchain: Blockchain, isPresented: Binding<Bool>) {
        _viewModel = .init(wrappedValue: ZanoNetworkViewModel(blockchain: blockchain))
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: 32) {
                            ThemeText(String(localized: "zano_network.description", bundle: .module), style: .subhead)
                                .padding(.horizontal, 16)

                            ListSection {
                                ForEach(viewModel.defaultItems) { item in
                                    nodeCell(item: item) {
                                        viewModel.selectNode(item)
                                    }
                                }
                            }

                            if !viewModel.customItems.isEmpty {
                                VStack(spacing: 0) {
                                    ThemeText(String(localized: "zano_network.added", bundle: .module), style: .subheadSB, colorStyle: .secondary)
                                        .padding(.horizontal, 16)
                                        .padding(.bottom, 12)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    ListSection {
                                        ForEach(viewModel.customItems) { item in
                                            nodeCell(item: item) {
                                                viewModel.selectNode(item)
                                            }
                                            .contextMenu {
                                                Button {
                                                    viewModel.removeCustomNode(item)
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
                                        ThemeText(String(localized: "zano_network.add_new", bundle: .module), style: .body)
                                    },
                                    action: {
                                        Coordinator.shared.present { isPresented in
                                            AddZanoNodeView(blockchainType: viewModel.blockchain.type, isPresented: isPresented)
                                        }
                                        stat(page: .blockchainSettingsZano, event: .openBlockchainSettingsZanoAdd(chainUid: viewModel.blockchain.type.uid))
                                    }
                                )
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
                }
            }
        }
    }

    private func nodeCell(item: ZanoNetworkViewModel.NodeItem, action: @escaping () -> Void) -> some View {
        Cell(
            middle: {
                MultiText(title: item.name, subtitle: item.url)
            },
            right: {
                if item.selected {
                    Image.checkIcon
                }
            },
            action: action
        )
    }
}
