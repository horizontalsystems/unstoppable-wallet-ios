import Foundation
import MarketKit

/// Assembles the single `USwapMultiSwapProvider` from its per-chain builders. Everything it needs is
/// passed in, so `Core` can build it while it is still being initialised.
enum USwapProviderBuilder {
    struct Dependencies {
        let adapterManager: AdapterManager
        let evmBlockchainManager: EvmBlockchainManager
        let tronKitManager: TronKitManager
        let accountManager: AccountManager
        let localStorage: LocalStorage
        let registry: BlockchainRegistry
    }

    static func make(
        api: USwapMultiSwapApi,
        assetCatalog: USwapAssetCatalog,
        providerManager: MultiSwapProviderManager,
        dependencies: Dependencies
    ) -> USwapMultiSwapProvider {
        USwapMultiSwapProvider(
            api: api,
            assetCatalog: assetCatalog,
            commitRequestBuilder: USwapCommitRequestBuilder(),
            tracker: tracker(api: api, localStorage: dependencies.localStorage),
            rateQuoteFactory: rateQuoteFactory(dependencies: dependencies),
            finalQuoteFactory: finalQuoteFactory(dependencies: dependencies),
            providerManager: providerManager
        )
    }

    /// Nothing built here may read `Core.shared`: `make` runs inside `Core.init`, before `Core.instance` is set.
    private static func rateQuoteFactory(dependencies: Dependencies) -> USwapRateQuoteFactory {
        USwapRateQuoteFactory(
            builders: [
                USwapAllowanceRateQuoteBuilder(allowanceHelper: MultiSwapAllowanceHelper(adapterManager: dependencies.adapterManager)),
                USwapPlainRateQuoteBuilder(),
            ]
        )
    }

    private static func finalQuoteFactory(dependencies: Dependencies) -> USwapFinalQuoteFactory {
        let adapterManager = dependencies.adapterManager

        var legacyBuilders: [USwapFinalQuoteBuilder] = [
            USwapEvmFinalQuoteBuilder(
                evmBlockchainManager: dependencies.evmBlockchainManager,
                evmFeeEstimator: EvmFeeEstimator(),
                adapterManager: adapterManager
            ),
            USwapUtxoFinalQuoteBuilder(adapterManager: adapterManager),
        ]
        var vaultDepositChains = Set<BlockchainType>()
        // A plugin that takes the built-in Tron entry's place builds Tron's final quotes itself: both would match a Tron
        // sell, and the factory refuses an input more than one builder supports.
        if dependencies.registry.swapCapability(for: .tron) == nil {
            legacyBuilders.append(USwapTronFinalQuoteBuilder(
                tronKitManager: dependencies.tronKitManager,
                adapterManager: adapterManager
            ))
            vaultDepositChains.insert(.tron)
        }
        let pluginBuilders = dependencies.registry.swapCapabilities.flatMap { $0.uSwapFinalQuoteBuilders(adapterManager: adapterManager) }

        return USwapFinalQuoteFactory(builders: legacyBuilders + pluginBuilders, vaultDepositChains: vaultDepositChains)
    }

    private static func tracker(api: USwapMultiSwapApi, localStorage: LocalStorage) -> USwapTracker {
        USwapTracker(
            api: api,
            shouldSimulateFailure: {
                AppConfig.showDevTools && localStorage.simulateFailSwap == .server
            }
        )
    }
}
