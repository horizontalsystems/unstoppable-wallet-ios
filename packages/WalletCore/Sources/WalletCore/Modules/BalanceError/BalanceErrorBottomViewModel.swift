import Combine
import MarketKit
import SwiftUI

class BalanceErrorBottomViewModel: ObservableObject {
    private let adapterManager = Core.shared.adapterManager
    private let btcBlockchainManager = Core.shared.btcBlockchainManager
    private let evmBlockchainManager = Core.shared.evmBlockchainManager
    private let reachabilityManager = Core.shared.reachabilityManager
    private let registry = Core.shared.registry

    let item: Item

    init(wallet: Wallet, error: String) {
        var sourceType: SourceType?

        if let destination = registry.networkSettingsCapability(for: wallet.token.blockchainType)?.changeSourceDestination(wallet: wallet) {
            sourceType = .plugin(destination: destination)
        } else if let blockchain = btcBlockchainManager.blockchain(token: wallet.token) {
            sourceType = .btc(blockchain: blockchain)
        } else if let blockchain = evmBlockchainManager.blockchain(token: wallet.token) {
            sourceType = .evm(blockchain: blockchain)
        } else if wallet.token.blockchainType == .tron {
            sourceType = .evm(blockchain: wallet.token.blockchain)
        } else if wallet.token.blockchainType == .monero {
            sourceType = .monero(blockchain: wallet.token.blockchain)
        } else if wallet.token.blockchainType == .zano {
            sourceType = .zano(blockchain: wallet.token.blockchain)
        } else if wallet.token.blockchainType == .zcash {
            sourceType = .zcash(blockchain: wallet.token.blockchain)
        } else if wallet.token.blockchainType == .thorChain || wallet.token.blockchainType == .mayaChain {
            sourceType = .thorChain(blockchain: wallet.token.blockchain)
        }

        item = Item(wallet: wallet, error: error, sourceType: sourceType)
    }

    func refresh(wallet: Wallet) {
        adapterManager.refresh(wallet: wallet)
    }
}

extension BalanceErrorBottomViewModel {
    struct Item: Identifiable {
        let wallet: Wallet
        let error: String
        let sourceType: SourceType?

        var id: String {
            wallet.id
        }
    }

    enum SourceType {
        case btc(blockchain: Blockchain)
        case evm(blockchain: Blockchain)
        case monero(blockchain: Blockchain)
        case zano(blockchain: Blockchain)
        case zcash(blockchain: Blockchain)
        case thorChain(blockchain: Blockchain)
        case plugin(destination: (Binding<Bool>) -> AnyView)
    }
}
