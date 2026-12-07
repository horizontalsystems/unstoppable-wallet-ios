import BitcoinCore
import EvmKit
import HsToolKit
import MarketKit
import RxRelay
import RxSwift

public class AdapterFactory {
    private let evmBlockchainManager: EvmBlockchainManager
    private let evmSyncSourceManager: EvmSyncSourceManager
    private let zcashNodeManager: ZcashNodeManager
    private let btcBlockchainManager: BtcBlockchainManager
    private let tronKitManager: TronKitManager
    private let registry: BlockchainRegistry
    private let restoreSettingsManager: RestoreSettingsManager
    private let coinManager: CoinManager
    private let spamWrapper: SpamWrapper
    private let evmLabelManager: EvmLabelManager

    public init(evmBlockchainManager: EvmBlockchainManager, evmSyncSourceManager: EvmSyncSourceManager, zcashNodeManager: ZcashNodeManager,
                btcBlockchainManager: BtcBlockchainManager, tronKitManager: TronKitManager,
                registry: BlockchainRegistry, restoreSettingsManager: RestoreSettingsManager, coinManager: CoinManager,
                spamWrapper: SpamWrapper, evmLabelManager: EvmLabelManager)
    {
        self.evmBlockchainManager = evmBlockchainManager
        self.evmSyncSourceManager = evmSyncSourceManager
        self.zcashNodeManager = zcashNodeManager
        self.btcBlockchainManager = btcBlockchainManager
        self.tronKitManager = tronKitManager
        self.registry = registry
        self.restoreSettingsManager = restoreSettingsManager
        self.coinManager = coinManager
        self.spamWrapper = spamWrapper
        self.evmLabelManager = evmLabelManager
    }

    private func evmAdapter(wallet: Wallet) -> IAdapter? {
        guard let blockchainType = evmBlockchainManager.blockchain(token: wallet.token)?.type, let evmKitWrapper = try? evmBlockchainManager.evmKitManager(blockchainType: blockchainType).evmKitWrapper(account: wallet.account, blockchainType: blockchainType) else {
            return nil
        }

        return EvmAdapter(evmKitWrapper: evmKitWrapper)
    }

    private func eip20Adapter(address: String, wallet: Wallet) -> IAdapter? {
        guard let blockchainType = evmBlockchainManager.blockchain(token: wallet.token)?.type, let evmKitWrapper = try? evmBlockchainManager.evmKitManager(blockchainType: blockchainType).evmKitWrapper(account: wallet.account, blockchainType: blockchainType), let baseToken = evmBlockchainManager.baseToken(blockchainType: blockchainType) else {
            return nil
        }

        return try? Eip20Adapter(
            evmKitWrapper: evmKitWrapper,
            contractAddress: address,
            wallet: wallet,
            baseToken: baseToken
        )
    }

    private func tronAdapter(wallet: Wallet) -> IAdapter? {
        guard let tronKitWrapper = try? tronKitManager.tronKitWrapper(account: wallet.account) else {
            return nil
        }

        return TronAdapter(tronKitWrapper: tronKitWrapper)
    }

    private func trc20Adapter(address: String, wallet: Wallet) -> IAdapter? {
        guard let tronKitWrapper = try? tronKitManager.tronKitWrapper(account: wallet.account),
              let baseToken = try? coinManager.token(query: .init(blockchainType: .tron, tokenType: .native))
        else {
            return nil
        }

        return try? Trc20Adapter(
            tronKitWrapper: tronKitWrapper,
            contractAddress: address,
            wallet: wallet,
            baseToken: baseToken,
            coinManager: coinManager,
            evmLabelManager: evmLabelManager
        )
    }
}

extension AdapterFactory {
    func evmTransactionsAdapter(transactionSource: TransactionSource) -> ITransactionsAdapter? {
        let blockchainType = transactionSource.blockchainType

        if let evmKitWrapper = try? evmBlockchainManager.evmKitManager(blockchainType: blockchainType).evmKitWrapper,
           let baseToken = evmBlockchainManager.baseToken(blockchainType: blockchainType)
        {
            let syncSource = evmSyncSourceManager.syncSource(blockchainType: blockchainType)
            let adapter = EvmTransactionsAdapter(
                evmKitWrapper: evmKitWrapper,
                source: transactionSource,
                baseToken: baseToken,
                evmTransactionSource: syncSource.transactionSource,
                spamWrapper: spamWrapper
            )
            return TransactionsAdapterDecoratorFactory.decorate(adapter: adapter, source: transactionSource)
        }

        return nil
    }

    func tronTransactionsAdapter(transactionSource: TransactionSource) -> ITransactionsAdapter? {
        let query = TokenQuery(blockchainType: .tron, tokenType: .native)

        if let tronKitWrapper = tronKitManager.tronKitWrapper, let baseToken = try? coinManager.token(query: query) {
            let adapter = TronTransactionsAdapter(
                tronKitWrapper: tronKitWrapper,
                source: transactionSource,
                baseToken: baseToken,
                coinManager: coinManager,
                spamWrapper: spamWrapper,
                evmLabelManager: evmLabelManager
            )
            return TransactionsAdapterDecoratorFactory.decorate(adapter: adapter, source: transactionSource)
        }

        return nil
    }

    func adapter(wallet: Wallet) -> IAdapter? {
        if let capability = registry.adapterCapability(for: wallet.token.blockchain.type) {
            return capability.adapter(wallet: wallet)
        }

        switch (wallet.token.type, wallet.token.blockchain.type) {
        case (.derived, .bitcoin):
            let syncMode = btcBlockchainManager.syncMode(blockchainType: .bitcoin, accountOrigin: wallet.account.origin)
            return try? BitcoinAdapter(wallet: wallet, syncMode: syncMode)

        case (.addressType, .bitcoinCash):
            let syncMode = btcBlockchainManager.syncMode(blockchainType: .bitcoinCash, accountOrigin: wallet.account.origin)
            return try? BitcoinCashAdapter(wallet: wallet, syncMode: syncMode)

        case (.native, .ecash):
            let syncMode = btcBlockchainManager.syncMode(blockchainType: .ecash, accountOrigin: wallet.account.origin)
            return try? ECashAdapter(wallet: wallet, syncMode: syncMode)

        case (.derived, .litecoin):
            let syncMode = btcBlockchainManager.syncMode(blockchainType: .litecoin, accountOrigin: wallet.account.origin)
            return try? LitecoinAdapter(wallet: wallet, syncMode: syncMode)

        case (.native, .dash):
            let syncMode = btcBlockchainManager.syncMode(blockchainType: .dash, accountOrigin: wallet.account.origin)
            return try? DashAdapter(wallet: wallet, syncMode: syncMode)

        case (.native, .zcash):
            let restoreSettings = restoreSettingsManager.settings(accountId: wallet.account.id, blockchainType: .zcash)
            let zcashEndpoint = ZcashAdapter.endpoint(url: zcashNodeManager.node(blockchainType: .zcash).url)
            return try? ZcashAdapter(wallet: wallet, restoreSettings: restoreSettings, endpoint: zcashEndpoint)

        case (.native, .ethereum), (.native, .binanceSmartChain), (.native, .polygon), (.native, .avalanche), (.native, .optimism), (.native, .arbitrumOne), (.native, .gnosis), (.native, .fantom), (.native, .base), (.native, .zkSync), (.native, .robinhood), (.native, .arc):
            return evmAdapter(wallet: wallet)

        case let (.eip20(address), .ethereum), let (.eip20(address), .binanceSmartChain), let (.eip20(address), .polygon), let (.eip20(address), .avalanche), let (.eip20(address), .optimism), let (.eip20(address), .arbitrumOne), let (.eip20(address), .gnosis), let (.eip20(address), .fantom), let (.eip20(address), .base), let (.eip20(address), .zkSync), let (.eip20(address), .robinhood), let (.eip20(address), .arc):
            return eip20Adapter(address: address, wallet: wallet)

        case (.native, .tron):
            return tronAdapter(wallet: wallet)

        case let (.eip20(address), .tron):
            return trc20Adapter(address: address, wallet: wallet)

        default: ()
        }

        return nil
    }
}
