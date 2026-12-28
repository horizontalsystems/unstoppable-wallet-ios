import MarketKit
import SwiftUI
import WalletBitcoin
import WalletCore

struct BtcBlockchainSettingsView: View {
    @StateObject private var viewModel: BtcBlockchainSettingsViewModel
    @Binding private var isPresented: Bool

    init(blockchain: Blockchain, service: BitcoinRestoreSettingsService, isPresented: Binding<Bool>) {
        _viewModel = .init(wrappedValue: BtcBlockchainSettingsViewModel(blockchain: blockchain, service: service))
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: 32) {
                            ThemeText("btc_blockchain_settings.restore_source.description".localized, style: .subhead)
                                .padding(.horizontal, 16)

                            ListSection {
                                ForEach(viewModel.restoreModes) { restoreMode in
                                    Cell(
                                        left: {
                                            switch restoreMode {
                                            case .blockchair:
                                                Image("blockchair_32")
                                            case .hybrid:
                                                Image("api_placeholder_32")
                                            case .blockchain:
                                                BlockchainIcon(blockchainType: viewModel.blockchain.type)
                                            }
                                        },
                                        middle: {
                                            MultiText(
                                                title: restoreMode.title(blockchain: viewModel.blockchain),
                                                subtitle: restoreMode.description
                                            )
                                        },
                                        right: {
                                            if restoreMode == viewModel.selectedRestoreMode {
                                                Image.checkIcon
                                            }
                                        },
                                        action: {
                                            viewModel.selectedRestoreMode = restoreMode
                                        }
                                    )
                                }
                            }

                            AlertCardView(.init(text: "btc_blockchain_settings.restore_source.alert".localized(viewModel.blockchain.name), type: .caution, style: .inline))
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
