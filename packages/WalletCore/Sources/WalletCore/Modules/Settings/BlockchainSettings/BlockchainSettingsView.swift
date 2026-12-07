import Kingfisher
import MarketKit
import SwiftUI

struct BlockchainSettingsView: View {
    @ObservedObject var viewModel: BlockchainSettingsViewModel

    var body: some View {
        ScrollableThemeView {
            VStack(spacing: .margin32) {
                ListSection {
                    ForEach(viewModel.btcItems, id: \.blockchain.uid) { item in
                        ItemView(item: item)
                    }
                }

                ListSection {
                    ForEach(viewModel.evmItems, id: \.blockchain.uid) { item in
                        ItemView(item: item)
                    }
                    if let tronItem = viewModel.tronItem {
                        ItemView(item: tronItem)
                    }
                    ForEach(viewModel.afterSyncSourcesItems, id: \.blockchain.uid) { item in
                        ItemView(item: item)
                    }
                }
            }
            .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
        }
        .navigationTitle("settings.blockchain_settings".localized)
    }

    struct ItemView: View {
        let item: BlockchainSettingsViewModel.Item

        var body: some View {
            Cell(
                left: { BlockchainIcon(blockchainType: item.blockchain.type) },
                middle: { MultiText(title: item.blockchain.name, subtitle: item.title) },
                right: { Image.disclosureIcon },
                action: {
                    switch item.type {
                    case .evm:
                        Coordinator.shared.present { isPresented in
                            EvmNetworkView(blockchain: item.blockchain, isPresented: isPresented)
                        }

                        stat(page: .blockchainSettings, event: .openBlockchainSettingsEvm(chainUid: item.blockchain.uid))
                    case .btc:
                        Coordinator.shared.present { isPresented in
                            BtcBlockchainSettingsView(blockchain: item.blockchain, isPresented: isPresented)
                        }

                        stat(page: .blockchainSettings, event: .openBlockchainSettingsBtc(chainUid: item.blockchain.uid))
                    case .zcash:
                        Coordinator.shared.present { isPresented in
                            NodeNetworkView(blockchain: item.blockchain, isPresented: isPresented)
                        }

                        stat(page: .blockchainSettings, event: .openBlockchainSettingsZcash)
                    case let .plugin(pluginItem):
                        Coordinator.shared.present { isPresented in
                            pluginItem.destination(item.blockchain, isPresented)
                        }

                        if let event = pluginItem.openStatEvent {
                            stat(page: .blockchainSettings, event: event)
                        }
                    }
                }
            )
        }
    }
}

public struct BlockchainIcon: View {
    let blockchainType: BlockchainType
    var size: CGFloat = .iconSize32

    public init(blockchainType: BlockchainType, size: CGFloat = .iconSize32) {
        self.blockchainType = blockchainType
        self.size = size
    }

    public var body: some View {
        // the corners keep their proportion to the icon: 8 at the default 32
        let shape = RoundedRectangle(cornerRadius: size / 4)

        KFImage.url(URL(string: blockchainType.imageUrl))
            .resizable()
            .placeholder { shape.fill(Color.themeBlade) }
            .clipShape(shape)
            .frame(size: size)
    }
}
