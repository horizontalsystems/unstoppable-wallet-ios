import MarketKit
import SwiftUI
import WalletCore

struct MoneroNetworkView: View {
    @StateObject private var viewModel: MoneroNetworkViewModel
    @Binding private var isPresented: Bool

    init(blockchain: Blockchain, isPresented: Binding<Bool>) {
        _viewModel = .init(wrappedValue: MoneroNetworkViewModel(blockchain: blockchain))
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: 32) {
                            ThemeText(String(localized: "monero_network.description", bundle: .module), style: .subhead)
                                .padding(.horizontal, 16)

                            ListSection {
                                Cell(
                                    middle: {
                                        MultiText(title: String(localized: "monero_network.auto_select", bundle: .module), subtitle: String(localized: "monero_network.auto_select.description", bundle: .module))
                                    },
                                    right: {
                                        ThemeToggle(isOn: $viewModel.autoSelectEnabled)
                                    }
                                )
                            }

                            ListSection {
                                ForEach(viewModel.defaultItems) { item in
                                    nodeCell(item: item)
                                }
                            }

                            if !viewModel.customItems.isEmpty {
                                VStack(spacing: 0) {
                                    ThemeText(String(localized: "monero_network.added", bundle: .module), style: .subheadSB, colorStyle: .secondary)
                                        .padding(.horizontal, 16)
                                        .padding(.bottom, 12)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    ListSection {
                                        ForEach(viewModel.customItems) { item in
                                            nodeCell(item: item)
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
                                        ThemeText(String(localized: "monero_network.add_new", bundle: .module), style: .body)
                                    },
                                    action: {
                                        Coordinator.shared.present { isPresented in
                                            AddMoneroNodeView(blockchainType: viewModel.blockchain.type, isPresented: isPresented)
                                        }
                                        stat(page: .blockchainSettingsMonero, event: .openBlockchainSettingsMoneroAdd(chainUid: viewModel.blockchain.type.uid))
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { viewModel.refreshPings() }) {
                        Image(systemName: "arrow.clockwise")
                    }
                }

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

    private func nodeCell(item: MoneroNetworkViewModel.NodeItem) -> some View {
        Cell(
            middle: {
                MultiText(title: item.name, subtitle: item.url)
            },
            right: {
                pingBadge(state: viewModel.pingStates[item.url])

                if item.selected {
                    Image.checkIcon
                }
            },
            // While auto-select is on, the fastest node wins - manual choice is disabled
            action: viewModel.autoSelectEnabled ? nil : {
                Coordinator.shared.present(type: .bottomSheet) { isPresented in
                    let initialTrusted = item.node.node.url == viewModel.selectedNode.node.url ? viewModel.selectedNode.node.isTrusted : item.isTrusted
                    MoneroNetworkNodeSettingsView(name: item.name, isTrusted: initialTrusted, isPresented: isPresented) { isTrusted in
                        viewModel.selectNode(item, isTrusted: isTrusted)
                    }
                }
            }
        )
    }

    @ViewBuilder private func pingBadge(state: MoneroNetworkViewModel.PingState?) -> some View {
        // Plain font/color instead of themeSubhead2, which expands to full width and would
        // float the badge mid-cell instead of keeping it at the trailing edge
        switch state {
        case .loading:
            LoaderIcon(size: .iconSize20)
        case .unreachable:
            Text(String(localized: "monero_network.unreachable", bundle: .module)).font(.themeSubhead2).foregroundColor(.themeLucian)
        case let .reachable(text, level):
            switch level {
            case .good: Text(text).font(.themeSubhead2).foregroundColor(.themeRemus)
            case .medium: Text(text).font(.themeSubhead2).foregroundColor(.themeJacob)
            case .slow: Text(text).font(.themeSubhead2).foregroundColor(.themeGray)
            }
        case nil:
            EmptyView()
        }
    }
}

struct MoneroNetworkNodeSettingsView: View {
    let name: String

    @State var isTrusted: Bool
    @Binding var isPresented: Bool

    let onDone: (Bool) -> Void

    var body: some View {
        ThemeView(style: .list) {
            VStack(spacing: 0) {
                BSModule.view(for: .title(title: String(localized: "monero_network.settings.title", bundle: .module)))

                BSModule.view(for: .text(text: String(localized: "monero_network.settings.description", bundle: .module)))

                ListSection {
                    Cell(
                        middle: {
                            MultiText(title: String(localized: "monero_network.settings.trust", bundle: .module), subtitle: name)
                        },
                        right: {
                            ThemeToggle(isOn: $isTrusted)
                        }
                    )
                }
                .themeListStyle(.bordered)
                .padding(.horizontal, .margin16)
                .padding(.vertical, .margin8)

                BSModule.view(for: .buttonGroup(.init(buttons: [
                    .init(style: .primary, title: "button.done".localized) {
                        onDone(isTrusted)
                        isPresented = false
                    },
                ])))
            }
        }
    }
}
