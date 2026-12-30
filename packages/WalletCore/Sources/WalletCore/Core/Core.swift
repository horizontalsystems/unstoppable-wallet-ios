import Foundation
import GRDB
import HsToolKit
import MarketKit
import UIKit

public class Core {
    public static var instance: Core?

    public static func initApp(config: Config, widgetRefresher: IWidgetRefresher? = nil) throws {
        try initApp(config: config, plugins: BuiltInPlugins.all(), widgetRefresher: widgetRefresher)
    }

    /// Starts `Core` with `plugins`. Generic code reaches a chain only through the registry, so a list without
    /// a plugin runs without that chain. `chainUIs` are the host's screens of those plugins: a plugin without one
    /// runs with the generic screens. Called on the main thread.
    public static func initApp(config: Config, plugins: [BlockchainPlugin], chainUIs: [ChainUI] = [], widgetRefresher: IWidgetRefresher? = nil) throws {
        dispatchPrecondition(condition: .onQueue(.main))

        let core = try Core(config: config, plugins: plugins, chainUIs: chainUIs, widgetRefresher: widgetRefresher)
        instance = core

        core.accountPublicKeyManager.startBackfill(accounts: core.accountManager.allAccounts)

        core.handlerRegistrations.install(blockchainTypes: core.registry.supportedTypes)
        core.registry.chainUIs.forEach { $0.start() }
        if let walletConnect = core.walletConnect {
            WCSendHandlerProvider.registry = walletConnect.sendHandlerRegistry
            SendHandlerFactory.register(WCSendHandlerProvider.self)
            walletConnect.start()
        }
        // EvmKit syncers/decorators are registered by each app (no shared fallback): stable in StableCore, the
        // unstoppable app in its own initCore (registers a provider over defaultSyncers/defaultDecorators).

        // Event handlers attach post-init deliberately: the first event cannot arrive before the UI exists,
        // and this keeps one attach point for both built-in and future app-registered handlers.
        let appEventHandlerFactory = AppEventHandlerFactory(
            marketKit: core.marketKit,
            walletConnect: core.walletConnect,
            cloudBackupManager: core.cloudBackupManager,
            accountManager: core.accountManager,
            lockManager: core.lockManager
        )

        for handler in appEventHandlerFactory.handlers() {
            core.appEventHandler.append(handler: handler)
        }

        DeepLinkRouteFactory.assertCoherence(handlerKinds: AppEventHandlerFactory.resolved())
        DeepLinkPresenterFactory.assertCoherence(handlerKinds: AppEventHandlerFactory.resolved())
    }

    public static var shared: Core {
        instance!
    }

    // Set by each app, because the service needs a USwapMultiSwapApi the app configures. Left nil,
    // private send is simply unavailable and nothing else changes.
    public static var privateSendService: PrivateSendService?
    public static var crossPayService: CrossPayService?

    let config: Config

    public let marketKit: MarketKit.Kit

    public let databaseDirectoryURL: URL
    public let userDefaultsStorage: UserDefaultsStorage
    let localStorage: LocalStorage
    let keychainStorage: KeychainStorage

    public let coverManager: CoverManager
    let pasteboardManager: PasteboardManager
    public let reachabilityManager: ReachabilityManager
    let appIconManager: AppIconManager
    let biometryManager: BiometryManager
    let passcodeManager: PasscodeManager
    public let lockManager: LockManager
    let lockoutManager: LockoutManager
    let keychainManager: KeychainManager
    let secureStorageRecoveryManager: SecureStorageRecoveryManager
    let themeManager: ThemeManager
    let brandColorManager: BrandColorManager
    let systemInfoManager: SystemInfoManager
    let testNetManager: TestNetManager
    let deepLinkManager: DeepLinkManager
    let deeplinkStorage: DeeplinkStorage
    let launchScreenManager: LaunchScreenManager
    let appSettingManager: AppSettingManager
    let securityManager: SecurityManager
    public let balanceHiddenManager: BalanceHiddenManager
    let balanceConversionManager: BalanceConversionManager
    let walletButtonHiddenManager: WalletButtonHiddenManager
    let priceChangeModeManager: PriceChangeModeManager

    let appVersionStorage: AppVersionStorage
    let appVersionManager: AppVersionManager

    let logRecordManager: LogRecordManager
    let logger: Logger

    let currencyManager: CurrencyManager
    public let networkManager: NetworkManager
    let termsManager: TermsManager
    let watchlistManager: WatchlistManager
    let contactManager: ContactBookManager

    public let accountManager: AccountManager
    public let accountPublicKeyManager: AccountPublicKeyManager
    public let signerProvider: any ISignerProvider
    public let secretExporter: any IAccountSecretExporter
    let accountRestoreWarningManager: AccountRestoreWarningManager
    public let accountFactory: AccountFactory
    let backupManager: BackupManager
    let enabledWalletCacheManager: EnabledWalletCacheManager
    public let walletManager: WalletManager
    public let coinManager: CoinManager
    let passcodeLockManager: PasscodeLockManager
    let amountRoundingManager: AmountRoundingManager
    let recentAddressManager: RecentAddressManager

    public let evmSyncSourceManager: EvmSyncSourceManager
    let restoreStateManager: RestoreStateManager
    public let evmBlockchainManager: EvmBlockchainManager
    let evmLabelManager: EvmLabelManager
    public let tronAccountManager: TronAccountManager

    let restoreSettingsManager: RestoreSettingsManager
    let predefinedBlockchainService: PredefinedBlockchainService

    let feeCoinProvider: FeeCoinProvider

    let walletConnect: WCManager?

    public let registry: BlockchainRegistry
    let handlerRegistrations: HandlerRegistrations
    public let adapterManager: AdapterManager
    public let transactionAdapterManager: TransactionAdapterManager
    let rateAppManager: RateAppManager
    let backupPromptManager: BackupPromptManager

    let appBackupProvider: AppBackupProvider
    let cloudBackupManager: CloudBackupManager

    let statManager: StatManager

    let spamWrapper: SpamWrapper

    let openCryptoPay: OpenCryptoPayModule
    let transactionInfoExtraFactory: TransactionInfoExtraFactory
    let appWorkerRegistry: AppWorkerRegistry
    let backgroundTaskManager: BackgroundTaskManager

    let purchaseManager: PurchaseManager

    let kitCleaner: KitCleaner
    public let appManager: AppManager

    let appEventHandler: EventHandler

    let performanceDataManager: PerformanceDataManager
    let releaseNotesService: ReleaseNotesService

    private let startScreenAlertManager: StartScreenAlertManager
    private let deepLinkViewManager: DeepLinkViewManager

    let valueFormatter: CurrencyValueFormatter

    public let swapAssetStorage: SwapAssetStorage
    let swapProviderManager: MultiSwapProviderManager
    /// The one token catalog (`GET /v3/tokens/all`), shared by the swap screen, Private Send and CrossPay.
    public let swapAssetCatalog: USwapAssetCatalog
    /// The one swap provider: every route the backend quotes is served through it.
    public let swapProvider: USwapMultiSwapProvider
    public let swapProviderInfoManager: SwapProviderInfoManager
    public let swapHistoryManager: SwapHistoryManager

    public let createPasskeyAccountService: CreatePasskeyAccountService

    init(config: Config, plugins: [BlockchainPlugin], chainUIs: [ChainUI], widgetRefresher: IWidgetRefresher?) throws {
        self.config = config

        databaseDirectoryURL = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let databaseURL = databaseDirectoryURL.appendingPathComponent("bank.sqlite")
        let dbPool = try DatabasePool(path: databaseURL.path)

        let logRecordStorage = LogRecordStorage(dbPool: dbPool)
        logRecordManager = LogRecordManager(storage: logRecordStorage)
        logger = Logger(minLogLevel: .error, storage: logRecordManager)

        userDefaultsStorage = UserDefaultsStorage()
        localStorage = LocalStorage(userDefaultsStorage: userDefaultsStorage)
        keychainStorage = KeychainStorage(service: "io.horizontalsystems.bank.dev", logger: logger)
        let sharedLocalStorage = SharedLocalStorage()

        try StorageMigrator.migrate(dbPool: dbPool, localStorage: localStorage)

        marketKit = try MarketKit.Kit.instance(
            hsApiBaseUrl: AppConfig.marketApiUrl,
            hsProviderApiKey: AppConfig.hsProviderApiKey,
            minLogLevel: .error
        )
        marketKit.sync()

        pasteboardManager = PasteboardManager()
        reachabilityManager = ReachabilityManager()
        appIconManager = AppIconManager()
        biometryManager = BiometryManager(userDefaultsStorage: userDefaultsStorage)
        passcodeManager = PasscodeManager(biometryManager: biometryManager, keychainStorage: keychainStorage)
        lockoutManager = LockoutManager(keychainStorage: keychainStorage)
        // a first PIN cannot be guarded by counters that cannot be read: they are reset to their defaults first
        passcodeManager.willSetFirstPasscode = { [weak lockoutManager] in
            try lockoutManager?.resetIfUnreadable()
        }
        let accountRecordStorage = AccountRecordStorage(dbPool: dbPool)
        keychainManager = KeychainManager(storage: keychainStorage, userDefaultsStorage: userDefaultsStorage, hasAccountRecords: { try accountRecordStorage.hasRecords() })
        lockManager = LockManager(passcodeManager: passcodeManager, lockoutManager: lockoutManager, keychainManager: keychainManager, userDefaultsStorage: userDefaultsStorage)
        // the wipe runs in `didFinishLaunching`, after this init has read the PIN and counters: read them again.
        // Accounts need no reload: the wipe runs only when the database has no account records
        keychainManager.onCleared = { [weak passcodeManager, weak lockoutManager, weak lockManager] in
            passcodeManager?.reloadAfterKeychainClear()
            lockoutManager?.reloadAfterKeychainClear()
            lockManager?.handleKeychainCleared()
        }
        coverManager = CoverManager(lockManager: lockManager)
        themeManager = ThemeManager.shared
        brandColorManager = BrandColorManager.shared
        systemInfoManager = SystemInfoManager()
        testNetManager = TestNetManager(userDefaultsStorage: userDefaultsStorage)
        deepLinkManager = DeepLinkManager(matchers: DeepLinkRouteFactory.matchers())
        deeplinkStorage = DeeplinkStorage()
        launchScreenManager = LaunchScreenManager(userDefaultsStorage: userDefaultsStorage)
        appSettingManager = AppSettingManager(userDefaultsStorage: userDefaultsStorage)
        securityManager = SecurityManager(localStorage: localStorage)
        balanceHiddenManager = BalanceHiddenManager(userDefaultsStorage: userDefaultsStorage)
        balanceConversionManager = BalanceConversionManager(marketKit: marketKit, userDefaultsStorage: userDefaultsStorage, tokenQueries: config.productDefaults.balanceConversionTokenQueries)
        walletButtonHiddenManager = WalletButtonHiddenManager(userDefaultsStorage: userDefaultsStorage)
        priceChangeModeManager = PriceChangeModeManager(storage: sharedLocalStorage)

        let appVersionRecordStorage = AppVersionRecordStorage(dbPool: dbPool)
        appVersionStorage = AppVersionStorage(storage: appVersionRecordStorage)
        appVersionManager = AppVersionManager(systemInfoManager: systemInfoManager, storage: appVersionStorage)

        currencyManager = CurrencyManager(storage: sharedLocalStorage)
        networkManager = NetworkManager(logger: logger)
        termsManager = TermsManager(userDefaultsStorage: userDefaultsStorage)

        watchlistManager = WatchlistManager(widgetRefresher: widgetRefresher, storage: sharedLocalStorage, priceChangeModeManager: priceChangeModeManager)

        contactManager = ContactBookManager(localStorage: localStorage, ubiquityContainerIdentifier: AppConfig.privateCloudContainer, helper: ContactBookHelper(), logger: logger)

        let accountStorage = AccountStorage(keychainStorage: keychainStorage, storage: accountRecordStorage)
        let activeAccountStorage = ActiveAccountStorage(dbPool: dbPool)
        accountManager = try AccountManager(passcodeManager: passcodeManager, accountStorage: accountStorage, activeAccountStorage: activeAccountStorage, initial: .success(accountStorage.loadAccounts()))
        let recoveryManager = SecureStorageRecoveryManager(
            keychainManager: keychainManager,
            passcodeManager: passcodeManager,
            lockoutManager: lockoutManager,
            accountManager: accountManager,
            lockManager: lockManager,
            logger: logger
        )
        secureStorageRecoveryManager = recoveryManager
        // before the first lock decision for a scene; never here in init, where a locked device would only wait and fail.
        // No wait while the app is in the background: nothing is on screen, and the foreground transition retries
        lockManager.onPrepareScene = { [weak recoveryManager] in
            let isBackground = UIApplication.shared.applicationState == .background
            recoveryManager?.recoverIfNeeded(waitUpTo: isBackground ? 0 : SecureStorageRecoveryManager.foregroundWait)
        }
        accountRestoreWarningManager = AccountRestoreWarningManager(accountManager: accountManager, userDefaultsStorage: userDefaultsStorage)
        accountFactory = AccountFactory(accountManager: accountManager)
        backupManager = BackupManager(accountManager: accountManager)

        let enabledWalletCacheStorage = EnabledWalletCacheStorage(dbPool: dbPool)
        enabledWalletCacheManager = EnabledWalletCacheManager(storage: enabledWalletCacheStorage, accountManager: accountManager)

        // no dependencies: built before the managers that need it, bootstrapped below once its context exists
        let registry = BlockchainRegistry(plugins: plugins, chainUIs: chainUIs)

        accountPublicKeyManager = try AccountPublicKeyManager(
            storage: AccountPublicKeyStorage(database: dbPool),
            logger: logger,
            publicKeyRequests: { registry.publicKeyRequests(account: $0) },
            accountExists: { [weak accountManager] id in accountManager?.allRecordIds.contains(id) ?? false },
            isBlocked: { PasscodeLockManager.invalidationPending }
        )
        accountManager.publicKeyManager = accountPublicKeyManager

        let pendingSecretRequestStore = PendingSecretRequestStore()
        accountManager.pendingSecretRequestStore = pendingSecretRequestStore

        let secretReader = SecretReader(
            source: KeychainSecretSource(keychainStorage: keychainStorage, recordStorage: accountRecordStorage),
            pendingRequestStore: pendingSecretRequestStore,
            isBlocked: { PasscodeLockManager.invalidationPending }
        )
        signerProvider = SignerProvider(secretReader: secretReader, publicKeyManager: accountPublicKeyManager)
        secretExporter = KeychainSecretExporter(secretReader: secretReader)

        let signingKeys = AccountSigningKeys(signerProvider: signerProvider, publicKeyManager: accountPublicKeyManager)

        let enabledWalletStorage = EnabledWalletStorage(dbPool: dbPool)
        let walletStorage = WalletStorage(marketKit: marketKit, storage: enabledWalletStorage, registry: registry)
        walletManager = WalletManager(accountManager: accountManager, storage: walletStorage)
        coinManager = CoinManager(marketKit: marketKit, walletManager: walletManager)
        passcodeLockManager = PasscodeLockManager(accountManager: accountManager, walletManager: walletManager)
        amountRoundingManager = AmountRoundingManager(storage: localStorage)
        recentAddressManager = RecentAddressManager(storage: RecentAddressStorage(dbPool: dbPool), localStorage: localStorage)

        let blockchainSettingRecordStorage = try BlockchainSettingRecordStorage(dbPool: dbPool)
        let blockchainSettingsStorage = BlockchainSettingsStorage(storage: blockchainSettingRecordStorage)

        let evmSyncSourceStorage = EvmSyncSourceStorage(dbPool: dbPool)
        evmSyncSourceManager = EvmSyncSourceManager(testNetManager: testNetManager, blockchainSettingsStorage: blockchainSettingsStorage, evmSyncSourceStorage: evmSyncSourceStorage)

        let restoreStateStorage = RestoreStateStorage(dbPool: dbPool)
        restoreStateManager = RestoreStateManager(storage: restoreStateStorage)

        let evmAccountManagerFactory = EvmAccountManagerFactory(accountManager: accountManager, walletManager: walletManager, restoreStateManager: restoreStateManager, marketKit: marketKit)
        evmBlockchainManager = EvmBlockchainManager(syncSourceManager: evmSyncSourceManager, testNetManager: testNetManager, marketKit: marketKit, accountManagerFactory: evmAccountManagerFactory, signingKeys: signingKeys)

        let hsLabelProvider = HsLabelProvider(networkManager: networkManager)
        let evmLabelStorage = EvmLabelStorage(dbPool: dbPool)
        let syncerStateStorage = SyncerStateStorage(dbPool: dbPool)
        evmLabelManager = EvmLabelManager(provider: hsLabelProvider, storage: evmLabelStorage, syncerStateStorage: syncerStateStorage)

        let tronKitManager = TronKitManager(testNetManager: testNetManager, evmSyncSourceManager: evmSyncSourceManager, signingKeys: signingKeys)
        tronAccountManager = TronAccountManager(accountManager: accountManager, walletManager: walletManager, marketKit: marketKit, tronKitManager: tronKitManager, restoreStateManager: restoreStateManager)

        let restoreSettingsStorage = RestoreSettingsStorage(dbPool: dbPool)
        restoreSettingsManager = RestoreSettingsManager(storage: restoreSettingsStorage)

        predefinedBlockchainService = PredefinedBlockchainService(restoreSettingsManager: restoreSettingsManager)

        feeCoinProvider = FeeCoinProvider(marketKit: marketKit)

        let scannedTransactionStorage = try ScannedTransactionStorage(dbPool: dbPool)
        spamWrapper = SpamWrapper(
            storage: scannedTransactionStorage,
            contactBookManager: contactManager,
            accountManager: accountManager,
            localStorage: localStorage,
            logger: logger
        )

        let pluginContext = PluginContext(
            marketKit: marketKit,
            walletManager: walletManager,
            coinManager: coinManager,
            accountManager: accountManager,
            restoreStateManager: restoreStateManager,
            restoreSettingsManager: restoreSettingsManager,
            testNetManager: testNetManager,
            blockchainSettingsStorage: blockchainSettingsStorage,
            spamWrapper: spamWrapper,
            autoEnableTokensOnReceive: config.autoEnableTokensOnReceive,
            appLabel: AppConfig.label,
            dbPool: dbPool,
            networkManager: networkManager,
            userDefaultsStorage: userDefaultsStorage,
            logger: logger,
            reachabilityManager: reachabilityManager,
            balanceHiddenManager: balanceHiddenManager,
            currencyManager: currencyManager,
            signerProvider: signerProvider,
            accountPublicKeys: accountPublicKeyManager,
            secretExporter: secretExporter,
            signingKeys: signingKeys
        )
        try registry.bootstrap(context: pluginContext)
        self.registry = registry
        handlerRegistrations = HandlerRegistrations.builtIn(plugins: registry.plugins, chainUIs: registry.chainUIs)

        let adapterFactory = AdapterFactory(
            evmBlockchainManager: evmBlockchainManager,
            evmSyncSourceManager: evmSyncSourceManager,
            tronKitManager: tronKitManager,
            registry: registry,
            restoreSettingsManager: restoreSettingsManager,
            coinManager: coinManager,
            spamWrapper: spamWrapper,
            evmLabelManager: evmLabelManager
        )
        adapterManager = AdapterManager(
            adapterFactory: adapterFactory,
            walletManager: walletManager,
            evmBlockchainManager: evmBlockchainManager,
            tronKitManager: tronKitManager,
            registry: registry
        )
        pluginContext.attach(adapterManager: adapterManager)
        transactionAdapterManager = TransactionAdapterManager(
            adapterManager: adapterManager,
            evmBlockchainManager: evmBlockchainManager,
            adapterFactory: adapterFactory,
            registry: registry
        )

        rateAppManager = RateAppManager(walletManager: walletManager, adapterManager: adapterManager, localStorage: localStorage)

        let chartRepository = ChartIndicatorsRepository(localStorage: localStorage)
        appBackupProvider = AppBackupProvider(
            accountManager: accountManager,
            accountFactory: accountFactory,
            secretExporter: secretExporter,
            walletManager: walletManager,
            watchlistManager: watchlistManager,
            evmSyncSourceManager: evmSyncSourceManager,
            restoreSettingsManager: restoreSettingsManager,
            chartRepository: chartRepository,
            localStorage: localStorage,
            languageManager: LanguageManager.shared,
            currencyManager: currencyManager,
            themeManager: themeManager,
            launchScreenManager: launchScreenManager,
            appIconManager: appIconManager,
            appSettingManager: appSettingManager,
            balanceConversionManager: balanceConversionManager,
            balanceHiddenManager: balanceHiddenManager,
            contactManager: contactManager,
            priceChangeModeManager: priceChangeModeManager,
            walletButtonHiddenManager: walletButtonHiddenManager,
            registry: registry
        )
        cloudBackupManager = CloudBackupManager(
            ubiquityContainerIdentifier: AppConfig.sharedCloudContainer,
            appBackupProvider: appBackupProvider,
            logger: logger
        )

        purchaseManager = PurchaseManager(localStorage: localStorage)

        let statStorage = StatStorage(dbPool: dbPool)
        statManager = StatManager(marketKit: marketKit, storage: statStorage, userDefaultsStorage: userDefaultsStorage, autoEnableStats: config.autoEnableStats)

        kitCleaner = KitCleaner(accountManager: accountManager, registry: registry)

        performanceDataManager = PerformanceDataManager(userDefaultsStorage: userDefaultsStorage)
        releaseNotesService = ReleaseNotesService(appVersionManager: appVersionManager)

        appEventHandler = EventHandler(deepLinkManager: deepLinkManager)

        deepLinkViewManager = DeepLinkViewManager(eventHandler: appEventHandler)

        startScreenAlertManager = StartScreenAlertManager(
            accountManager: accountManager,
            lockManager: lockManager,
            jailbreakService: JailbreakService(localStorage: localStorage),
            releaseNotesService: releaseNotesService,
            deeplinkManager: deepLinkManager,
            deeplinkStorage: deeplinkStorage
        )

        valueFormatter = CurrencyValueFormatter(amountRoundingManager: amountRoundingManager)

        openCryptoPay = OpenCryptoPayModule(
            dbPool: dbPool,
            networkManager: networkManager,
            walletManager: walletManager,
            accountManager: accountManager,
            broadcasterTypes: handlerRegistrations.openCryptoPayBroadcasters,
            logger: logger
        )

        transactionInfoExtraFactory = TransactionInfoExtraFactory()
        transactionInfoExtraFactory.register(OpenCryptoPayTransactionInfoProvider(manager: openCryptoPay.paymentManager, accountManager: accountManager))

        let swapStorage = SwapStorage(dbPool: dbPool, marketKit: marketKit)
        swapHistoryManager = SwapHistoryManager(accountManager: accountManager, storage: swapStorage)

        backgroundTaskManager = BackgroundTaskManager()

        appManager = AppManager(
            widgetRefresher: widgetRefresher,
            accountManager: accountManager,
            walletManager: walletManager,
            adapterManager: adapterManager,
            lockManager: lockManager,
            keychainManager: keychainManager,
            passcodeLockManager: passcodeLockManager,
            kitCleaner: kitCleaner,
            coverManager: coverManager,
            appVersionManager: appVersionManager,
            rateAppManager: rateAppManager,
            logRecordManager: logRecordManager,
            deeplinkStorage: deeplinkStorage,
            evmLabelManager: evmLabelManager,
            balanceHiddenManager: balanceHiddenManager,
            statManager: statManager,
            registry: registry,
            swapHistoryManager: swapHistoryManager,
            secureStorageRecoveryManager: secureStorageRecoveryManager
        )
        pluginContext.attach(appManager: appManager, backgroundTaskManager: backgroundTaskManager)

        if AppEventHandlerFactory.resolved().contains(.walletConnect) {
            walletConnect = try WCManager.instance(
                dbPool: dbPool,
                evmBlockchainManager: evmBlockchainManager,
                registry: registry,
                accountManager: accountManager,
                coinManager: coinManager,
                lockManager: lockManager,
                appManager: appManager,
                securityManager: securityManager,
                networkManager: networkManager,
                logger: logger
            )
        } else {
            walletConnect = nil
        }

        appWorkerRegistry = AppWorkerRegistry(appManager: appManager)
        appWorkerRegistry.register(provider: openCryptoPay.proofWorkerProvider)

        backupPromptManager = BackupPromptManager(
            accountManager: accountManager,
            walletManager: walletManager,
            adapterManager: adapterManager,
            cloudBackupManager: cloudBackupManager,
            lockManager: lockManager,
            appManager: appManager,
            localStorage: localStorage
        )

        swapAssetStorage = SwapAssetStorage(dbPool: dbPool)
        // The provider directory first: the catalog's private-send gate and the provider's venue lookups read it.
        swapProviderManager = MultiSwapProviderManager(storage: SwapProviderStorage(dbPool: dbPool), networkManager: networkManager, apiKey: AppConfig.uswapApiKey)

        let uSwapApi = SwapProviderResolver.uSwapApi(networkManager: networkManager)
        swapAssetCatalog = USwapAssetCatalog(api: uSwapApi, storage: swapAssetStorage, localStorage: localStorage, providerManager: swapProviderManager, registry: registry)
        swapProvider = USwapProviderBuilder.make(
            api: uSwapApi,
            assetCatalog: swapAssetCatalog,
            providerManager: swapProviderManager,
            dependencies: .init(
                adapterManager: adapterManager,
                evmBlockchainManager: evmBlockchainManager,
                tronKitManager: tronAccountManager.tronKitManager,
                accountManager: accountManager,
                localStorage: localStorage,
                registry: registry
            )
        )
        swapProviderInfoManager = SwapProviderInfoManager(networkManager: networkManager, apiKey: AppConfig.uswapApiKey)

        createPasskeyAccountService = CreatePasskeyAccountService(
            accountFactory: accountFactory,
            accountManager: accountManager,
            walletManager: walletManager
        )
    }
}

public extension Core {
    func logError(message: String, context: [String]? = nil, save: Bool = true) {
        logger.log(level: .error, message: message, context: context, save: save)
    }

    struct Config {
        let autoEnableTokensOnReceive: Bool
        let autoEnableStats: Bool
        let productDefaults: ProductDefaults

        public init(autoEnableTokensOnReceive: Bool = true, autoEnableStats: Bool = false, productDefaults: ProductDefaults = ProductDefaults()) {
            self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
            self.autoEnableStats = autoEnableStats
            self.productDefaults = productDefaults
        }
    }
}
