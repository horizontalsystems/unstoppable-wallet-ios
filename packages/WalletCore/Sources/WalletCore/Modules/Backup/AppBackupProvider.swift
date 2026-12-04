import Foundation
import MarketKit

class AppBackupProvider {
    /// Android accepts a full backup only with version 2 (BackupProvider.validate); bumping it breaks
    /// cross-platform restore — see AccountTypeBackupCodec for the rest of the format contract
    private static let version = 2

    private let accountManager: AccountManager
    private let accountFactory: AccountFactory
    private let walletManager: WalletManager
    private let watchlistManager: WatchlistManager
    private let evmSyncSourceManager: EvmSyncSourceManager
    private let moneroNodeManager: MoneroNodeManager
    private let zanoNodeManager: ZanoNodeManager
    private let zcashNodeManager: ZcashNodeManager
    private let thorChainEndpointManager: ThorChainEndpointManager
    private let btcBlockchainManager: BtcBlockchainManager
    private let restoreSettingsManager: RestoreSettingsManager
    private let chartRepository: ChartIndicatorsRepository
    private let localStorage: LocalStorage
    private let languageManager: LanguageManager
    private let currencyManager: CurrencyManager
    private let themeManager: ThemeManager
    private let launchScreenManager: LaunchScreenManager
    private let appIconManager: AppIconManager
    private let appSettingManager: AppSettingManager
    private let balanceConversionManager: BalanceConversionManager
    private let balanceHiddenManager: BalanceHiddenManager
    private let contactManager: ContactBookManager
    private let priceChangeModeManager: PriceChangeModeManager
    private let walletButtonHiddenManager: WalletButtonHiddenManager
    private let settingsBackupCapabilities: [SettingsBackupCapability]

    init(accountManager: AccountManager,
         accountFactory: AccountFactory,
         walletManager: WalletManager,
         watchlistManager: WatchlistManager,
         evmSyncSourceManager: EvmSyncSourceManager,
         moneroNodeManager: MoneroNodeManager,
         zanoNodeManager: ZanoNodeManager,
         zcashNodeManager: ZcashNodeManager,
         thorChainEndpointManager: ThorChainEndpointManager,
         btcBlockchainManager: BtcBlockchainManager,
         restoreSettingsManager: RestoreSettingsManager,
         chartRepository: ChartIndicatorsRepository,
         localStorage: LocalStorage,
         languageManager: LanguageManager,
         currencyManager: CurrencyManager,
         themeManager: ThemeManager,
         launchScreenManager: LaunchScreenManager,
         appIconManager: AppIconManager,
         appSettingManager: AppSettingManager,
         balanceConversionManager: BalanceConversionManager,
         balanceHiddenManager: BalanceHiddenManager,
         contactManager: ContactBookManager,
         priceChangeModeManager: PriceChangeModeManager,
         walletButtonHiddenManager: WalletButtonHiddenManager,
         registry: BlockchainRegistry)
    {
        self.accountManager = accountManager
        self.accountFactory = accountFactory
        self.walletManager = walletManager
        self.watchlistManager = watchlistManager
        self.evmSyncSourceManager = evmSyncSourceManager
        self.moneroNodeManager = moneroNodeManager
        self.zanoNodeManager = zanoNodeManager
        self.zcashNodeManager = zcashNodeManager
        self.thorChainEndpointManager = thorChainEndpointManager
        self.btcBlockchainManager = btcBlockchainManager
        self.restoreSettingsManager = restoreSettingsManager
        self.chartRepository = chartRepository
        self.localStorage = localStorage
        self.languageManager = languageManager
        self.currencyManager = currencyManager
        self.themeManager = themeManager
        self.launchScreenManager = launchScreenManager
        self.appIconManager = appIconManager
        self.appSettingManager = appSettingManager
        self.balanceConversionManager = balanceConversionManager
        self.balanceHiddenManager = balanceHiddenManager
        self.contactManager = contactManager
        self.priceChangeModeManager = priceChangeModeManager
        self.walletButtonHiddenManager = walletButtonHiddenManager
        settingsBackupCapabilities = registry.settingsBackupCapabilities
    }

    /// Parts of backups
    func enabledWallets(account: Account) -> [WalletBackup.EnabledWallet] {
        walletManager
            .wallets(account: account).map {
                let settings = restoreSettingsManager
                    .settings(accountId: account.id, blockchainType: $0.token.blockchainType)
                    .reduce(into: [:]) { $0[$1.0.rawValue] = $1.1 }

                return WalletBackup.EnabledWallet($0, settings: settings)
            }
    }

    private var swapProviders: [SettingsBackup.DefaultProvider] {
        EvmBlockchainManager
            .blockchainTypes
            .compactMap { blockchainType in
                localStorage.defaultProvider(blockchainType: blockchainType).map {
                    SettingsBackup.DefaultProvider(blockchainTypeId: blockchainType.uid, provider: $0.id)
                }
            }
    }

    private func defaultSettings(evmSyncSources: EvmSyncSourceManager.SyncSourceBackup, moneroNodes: MoneroNodeManager.NodeBackup, zanoNodes: ZanoNodeManager.NodeBackup, zcashEndpoints: ZcashNodeManager.NodeBackup, thorChainEndpoint: ThorChainEndpointManager.EndpointBackup) -> SettingsBackup {
        SettingsBackup(
            evmSyncSources: evmSyncSources,
            moneroNodes: moneroNodes,
            zanoNodes: zanoNodes,
            zcashEndpoints: zcashEndpoints,
            thorChainEndpoint: thorChainEndpoint,
            btcModes: [],
            remoteContactsSync: nil,
            swapProviders: [],
            chartIndicators: .init(
                ma: [
                    .init(period: 9, type: "ema", enabled: false),
                    .init(period: 25, type: "ema", enabled: false),
                    .init(period: 50, type: "ema", enabled: false),
                ],
                rsi: [.init(period: 12, enabled: false)],
                macd: [.init(slow: 26, fast: 12, signal: 9, enabled: false)]
            ),
            indicatorsShown: true,
            currentLanguage: "en",
            baseCurrency: "USD",
            mode: .system,
            showMarketTab: true,
            priceChangeMode: .hour24,
            launchScreen: .auto,
            conversionTokenQueryId: nil,
            balanceHideButtons: false,
            balancePrimaryValue: .coin,
            balanceAutoHide: false,
            appIcon: "Main"
        )
    }

    private func settings(evmSyncSources: EvmSyncSourceManager.SyncSourceBackup, moneroNodes: MoneroNodeManager.NodeBackup, zanoNodes: ZanoNodeManager.NodeBackup, zcashEndpoints: ZcashNodeManager.NodeBackup, thorChainEndpoint: ThorChainEndpointManager.EndpointBackup) -> SettingsBackup {
        SettingsBackup(
            evmSyncSources: evmSyncSources,
            moneroNodes: moneroNodes,
            zanoNodes: zanoNodes,
            zcashEndpoints: zcashEndpoints,
            thorChainEndpoint: thorChainEndpoint,
            btcModes: btcBlockchainManager.backup,
            remoteContactsSync: localStorage.remoteContactsSync,
            swapProviders: swapProviders,
            chartIndicators: chartRepository.backup,
            indicatorsShown: localStorage.indicatorsShown,
            currentLanguage: languageManager.currentLanguage,
            baseCurrency: currencyManager.baseCurrency.code,
            mode: themeManager.themeMode,
            showMarketTab: launchScreenManager.showMarket,
            priceChangeMode: priceChangeModeManager.priceChangeMode,
            launchScreen: launchScreenManager.launchScreen,
            conversionTokenQueryId: balanceConversionManager.conversionToken?.tokenQuery.id,
            balanceHideButtons: walletButtonHiddenManager.buttonHidden,
            balancePrimaryValue: appSettingManager.balancePrimaryValue,
            balanceAutoHide: balanceHiddenManager.balanceAutoHide,
            appIcon: appIconManager.appIcon.title
        )
    }

    /// The custom nodes of the plugins' sections in a backup read from a file.
    func pluginCustomNodeCount(raw: RawFullBackup) -> Int {
        settingsBackupCapabilities
            .compactMap { capability in raw.pluginSettingsSections[capability.settingsBackupKey].map { capability.customNodeCount(section: $0) } }
            .reduce(0, +)
    }

    func encrypt(accountIds: [String], passphrase: String) throws -> [CloudRestoreBackupListModule.RestoredBackup] {
        try accountIds.compactMap {
            accountManager.account(id: $0)
        }.compactMap {
            let walletBackup = try encrypt(account: $0, wallets: enabledWallets(account: $0), passphrase: passphrase)
            return CloudRestoreBackupListModule.RestoredBackup(name: $0.name, walletBackup: walletBackup)
        }
    }

    func fullBackup(accountIds: [String], sections: Set<BackupSection> = Set(BackupSection.allCases)) -> RawFullBackup {
        let accounts = accountIds
            .compactMap { accountManager.account(id: $0) }
            .compactMap { RawWalletBackup(account: $0, enabledWallets: enabledWallets(account: $0)) }

        let includeCustomRpc = sections.contains(.customRpc)
        let includePreferences = sections.contains(.preferences)

        let syncSources: EvmSyncSourceManager.SyncSourceBackup
        let moneroNodeBackup: MoneroNodeManager.NodeBackup
        let zanoNodeBackup: ZanoNodeManager.NodeBackup
        let zcashNodeBackup: ZcashNodeManager.NodeBackup
        let thorChainEndpointBackup: ThorChainEndpointManager.EndpointBackup

        if includeCustomRpc {
            syncSources = EvmSyncSourceManager.SyncSourceBackup(selected: evmSyncSourceManager.selectedSources, custom: [])
            moneroNodeBackup = MoneroNodeManager.NodeBackup(selected: moneroNodeManager.selectedNodes, custom: [])
            zanoNodeBackup = ZanoNodeManager.NodeBackup(selected: zanoNodeManager.selectedNodes, custom: [])
            zcashNodeBackup = ZcashNodeManager.NodeBackup(selected: zcashNodeManager.selectedNodes, custom: [], autoSelect: zcashNodeManager.autoSelectEnabled)
            thorChainEndpointBackup = thorChainEndpointManager.backup
        } else {
            syncSources = .init(selected: [], custom: [])
            moneroNodeBackup = .init(selected: [], custom: [])
            zanoNodeBackup = .init(selected: [], custom: [])
            zcashNodeBackup = .init(selected: [], custom: [], autoSelect: nil)
            thorChainEndpointBackup = .init(familyId: nil)
        }

        let settingsBackup: SettingsBackup
        if includePreferences {
            settingsBackup = settings(evmSyncSources: syncSources, moneroNodes: moneroNodeBackup, zanoNodes: zanoNodeBackup, zcashEndpoints: zcashNodeBackup, thorChainEndpoint: thorChainEndpointBackup)
        } else {
            settingsBackup = defaultSettings(evmSyncSources: syncSources, moneroNodes: moneroNodeBackup, zanoNodes: zanoNodeBackup, zcashEndpoints: zcashNodeBackup, thorChainEndpoint: thorChainEndpointBackup)
        }

        var pluginSettingsSections = [String: Data]()
        for capability in settingsBackupCapabilities {
            pluginSettingsSections[capability.settingsBackupKey] = try? capability.settingsBackupSection(includeCustomNodes: includeCustomRpc)
        }

        let watchlistIds = sections.contains(.favourites) ? watchlistManager.coinUids : []
        let contacts = sections.contains(.contacts) ? (contactManager.backupContactBook?.contacts ?? []) : []

        return RawFullBackup(
            accounts: accounts,
            watchlistIds: watchlistIds,
            contacts: contacts,
            settings: settingsBackup,
            customSyncSources: includeCustomRpc ? evmSyncSourceManager.customSources : [],
            customMoneroNodes: includeCustomRpc ? moneroNodeManager.customNodeRecords : [],
            customZanoNodes: includeCustomRpc ? zanoNodeManager.customNodeRecords : [],
            customZcashNodes: includeCustomRpc ? zcashNodeManager.customNodeRecords : [],
            pluginSettingsSections: pluginSettingsSections,
            sections: sections
        )
    }
}

extension AppBackupProvider {
    func restore(raws: [RawWalletBackup]) {
        let updated = raws.map { raw in
            let account = accountFactory.account(
                type: raw.account.type,
                origin: raw.account.origin,
                backedUp: raw.account.backedUp,
                fileBackedUp: raw.account.fileBackedUp,
                name: raw.account.name
            )
            return RawWalletBackup(account: account, enabledWallets: raw.enabledWallets, restoreSettings: raw.restoreSettings)
        }

        accountManager.save(accounts: updated.map(\.account))

        for raw in updated {
            let wallets = raw.enabledWallets.compactMap { (wallet: WalletBackup.EnabledWallet) -> EnabledWallet? in
                guard let tokenQuery = TokenQuery(id: wallet.tokenQueryId),
                      BlockchainType.supported.contains(tokenQuery.blockchainType)
                else {
                    return nil
                }

                if !wallet.settings.isEmpty {
                    var restoreSettings = [RestoreSettingType: String]()
                    for (key, value) in wallet.settings {
                        if let key = RestoreSettingType(rawValue: key) {
                            restoreSettings[key] = value
                        }
                    }
                    restoreSettingsManager.save(settings: restoreSettings, account: raw.account, blockchainType: tokenQuery.blockchainType)
                }

                return EnabledWallet(
                    tokenQueryId: wallet.tokenQueryId,
                    accountId: raw.account.id,
                    coinName: wallet.coinName,
                    coinCode: wallet.coinCode,
                    tokenDecimals: wallet.tokenDecimals
                )
            }
            // written after the per-wallet loop so the value from the account data wins over the
            // plain-text one in `enabled_wallets`, and lands even when that wallet is not enabled
            for (blockchainType, settings) in raw.restoreSettings {
                restoreSettingsManager.save(settings: settings, account: raw.account, blockchainType: blockchainType)
            }

            // saving wallets starts their adapters, which read the birthday height saved above
            walletManager.save(enabledWallets: wallets)
        }
    }

    func restore(raw: RawFullBackup, accountIds: Set<String>? = nil, sections: Set<BackupSection> = Set(BackupSection.allCases)) {
        let accountsToRestore: [RawWalletBackup]
        if let accountIds {
            accountsToRestore = raw.accounts.filter { accountIds.contains($0.account.id) }
        } else {
            accountsToRestore = raw.accounts
        }

        for wallet in accountsToRestore {
            restore(raws: [wallet])
        }

        if sections.contains(.favourites) {
            watchlistManager.add(coinUids: raw.watchlistIds)
        }

        if sections.contains(.contacts), !raw.contacts.isEmpty {
            try? contactManager.restore(contacts: raw.contacts, mergePolitics: .replace)
        }

        if sections.contains(.customRpc) {
            evmSyncSourceManager.restore(selected: raw.settings.evmSyncSources.selected, custom: raw.customSyncSources)
            moneroNodeManager.restore(selected: raw.settings.moneroNodes.selected, custom: raw.customMoneroNodes)
            zanoNodeManager.restore(selected: raw.settings.zanoNodes.selected, custom: raw.customZanoNodes)
            for capability in settingsBackupCapabilities {
                if let section = raw.pluginSettingsSections[capability.settingsBackupKey] {
                    capability.restoreSettingsBackupSection(section)
                }
            }
            zcashNodeManager.restore(selected: raw.settings.zcashEndpoints.selected, custom: raw.customZcashNodes, autoSelect: raw.settings.zcashEndpoints.autoSelect)
            thorChainEndpointManager.restore(backup: raw.settings.thorChainEndpoint)
        }

        if sections.contains(.preferences) {
            btcBlockchainManager.restore(backup: raw.settings.btcModes)
            chartRepository.restore(backup: raw.settings.chartIndicators)
            localStorage.restore(backup: raw.settings)
            if let currency = currencyManager.currencies.first(where: { $0.code == raw.settings.baseCurrency }) {
                currencyManager.baseCurrency = currency
            }

            themeManager.themeMode = raw.settings.mode
            launchScreenManager.showMarket = raw.settings.showMarketTab
            launchScreenManager.launchScreen = raw.settings.launchScreen
            priceChangeModeManager.priceChangeMode = raw.settings.priceChangeMode
            appSettingManager.balancePrimaryValue = raw.settings.balancePrimaryValue

            walletButtonHiddenManager.buttonHidden = raw.settings.balanceHideButtons
            balanceConversionManager.set(tokenQueryId: raw.settings.conversionTokenQueryId)
            balanceHiddenManager.set(balanceAutoHide: raw.settings.balanceAutoHide)
            let appIcon = AppIconManager.appIcon(title: raw.settings.appIcon)
            if appIconManager.appIcon != appIcon || appIconManager.isSystemIconOutOfSync {
                appIconManager.appIcon = appIcon
            }
        }
    }
}

extension AppBackupProvider {
    func decrypt(walletBackup: WalletBackup, name: String, passphrase: String) throws -> RawWalletBackup {
        let decoded = try AccountTypeBackupCodec.decrypt(
            crypto: walletBackup.crypto,
            type: walletBackup.type,
            passphrase: passphrase
        )

        return rawWalletBackup(decoded: decoded, walletBackup: walletBackup, name: name)
    }

    private func rawWalletBackup(decoded: AccountTypeBackupCodec.Decoded, walletBackup: WalletBackup, name: String) -> RawWalletBackup {
        let account = accountFactory.account(
            type: decoded.accountType,
            origin: .restored,
            backedUp: walletBackup.isManualBackedUp,
            fileBackedUp: walletBackup.isFileBackedUp,
            name: name
        )

        return RawWalletBackup(account: account, enabledWallets: walletBackup.enabledWallets, restoreSettings: decoded.restoreSettings)
    }

    func decrypt(fullBackup: FullBackup, passphrase: String) throws -> RawFullBackup {
        // decryption failures (wrong passphrase, tampered file) fail the whole restore; an account whose
        // data does not parse is skipped so the rest of the file still comes back
        let wallets = try fullBackup.wallets.compactMap { restored -> RawWalletBackup? in
            let data = try restored.walletBackup.crypto.decrypt(passphrase: passphrase)

            guard let decoded = AccountTypeBackupCodec.decode(data: data, type: restored.walletBackup.type) else {
                Core.shared.logger.log(level: .error, message: "Backup: skipped unreadable account \(restored.walletBackup.type.rawValue)")
                return nil
            }

            return rawWalletBackup(decoded: decoded, walletBackup: restored.walletBackup, name: restored.name)
        }

        guard fullBackup.rawWalletCount == 0 || !wallets.isEmpty else {
            throw CloudRestoreBackupListModule.RestoreError.invalidBackup
        }

        let contacts = try fullBackup.contacts.map { try ContactBookManager.decrypt(crypto: $0, passphrase: passphrase) }

        let customSources = try evmSyncSourceManager.decrypt(sources: fullBackup.settings.evmSyncSources.custom, passphrase: passphrase)
        let customMoneroNodes = try moneroNodeManager.decrypt(nodes: fullBackup.settings.moneroNodes.custom, passphrase: passphrase)
        let customZanoNodes = zanoNodeManager.decode(nodes: fullBackup.settings.zanoNodes.custom)
        let customZcashNodes = zcashNodeManager.decode(nodes: fullBackup.settings.zcashEndpoints.custom)

        // a section no registered plugin owns is not restored
        let crypto = BackupSectionCrypto(passphrase: passphrase)
        var pluginSettingsSections = [String: Data]()
        for capability in settingsBackupCapabilities {
            let section = try? fullBackup.settings.pluginSections[capability.settingsBackupKey]?.data()
            pluginSettingsSections[capability.settingsBackupKey] = try capability.decryptSettingsBackupSection(section, crypto: crypto)
        }

        return RawFullBackup(
            accounts: wallets,
            watchlistIds: fullBackup.watchlistIds,
            contacts: contacts ?? [],
            settings: fullBackup.settings,
            customSyncSources: customSources,
            customMoneroNodes: customMoneroNodes,
            customZanoNodes: customZanoNodes,
            customZcashNodes: customZcashNodes,
            pluginSettingsSections: pluginSettingsSections,
            sections: fullBackup.sections
        )
    }

    func encrypt(raw: RawFullBackup, passphrase: String, sections: Set<BackupSection>? = nil) throws -> FullBackup {
        let wallets = try raw.accounts.map {
            let walletBackup = try encrypt(account: $0.account, wallets: $0.enabledWallets, passphrase: passphrase)
            return CloudRestoreBackupListModule.RestoredBackup(name: $0.account.name, walletBackup: walletBackup)
        }

        let contacts = try ContactBookManager.encrypt(contacts: raw.contacts, passphrase: passphrase)
        let customEvmSyncSource = try evmSyncSourceManager.encrypt(sources: raw.customSyncSources, passphrase: passphrase)
        let customMoneroNode = try moneroNodeManager.encrypt(nodes: raw.customMoneroNodes, passphrase: passphrase)
        let customZanoNode = zanoNodeManager.encode(nodes: raw.customZanoNodes)
        let customZcashNode = zcashNodeManager.encode(nodes: raw.customZcashNodes)

        let crypto = BackupSectionCrypto(passphrase: passphrase)
        var pluginSections = [String: BackupJsonValue]()
        for capability in settingsBackupCapabilities {
            if let section = raw.pluginSettingsSections[capability.settingsBackupKey] {
                pluginSections[capability.settingsBackupKey] = try BackupJsonValue(data: capability.encryptSettingsBackupSection(section, crypto: crypto))
            }
        }

        let settingsBackup = raw.settings.withEncryptedCustom(
            evmSyncSources: .init(selected: raw.settings.evmSyncSources.selected, custom: customEvmSyncSource),
            moneroNodes: .init(selected: raw.settings.moneroNodes.selected, custom: customMoneroNode),
            zanoNodes: .init(selected: raw.settings.zanoNodes.selected, custom: customZanoNode),
            zcashEndpoints: .init(selected: raw.settings.zcashEndpoints.selected, custom: customZcashNode, autoSelect: raw.settings.zcashEndpoints.autoSelect),
            pluginSections: pluginSections
        )

        return FullBackup(
            id: UUID().uuidString,
            wallets: wallets,
            watchlistIds: raw.watchlistIds,
            contacts: contacts,
            settings: settingsBackup,
            sections: sections,
            version: AppBackupProvider.version,
            timestamp: Date().timeIntervalSince1970.rounded()
        )
    }

    func encrypt(account: Account, wallets: [WalletBackup.EnabledWallet], passphrase: String) throws -> WalletBackup {
        // Passkey accounts aren't portable-backup-able (device-bound credential + separate local storage);
        // the UI must not offer backup for them. Data-layer guard (moved off AccountType.Abstract).
        if case .passkeyOwned = account.type {
            throw CodingError.unsupportedAccountType
        }

        // Android reads a watch account's height from the account data only, so it is written there
        // as well as in the wallet's restore settings; a disabled wallet has no settings to read from
        let watchHeight = account.type.watchBirthdayBlockchainType
            .flatMap { restoreSettingsManager.settings(accountId: account.id, blockchainType: $0).birthdayHeight } ?? 0
        let message = AccountTypeBackupCodec.data(accountType: account.type, watchHeight: watchHeight)
        let crypto = try BackupCrypto.encrypt(data: message, passphrase: passphrase)

        return WalletBackup(
            crypto: crypto,
            enabledWallets: wallets,
            id: account.type.uniqueId().hs.hex,
            type: AccountType.Abstract(account.type),
            isManualBackedUp: account.backedUp,
            isFileBackedUp: account.fileBackedUp,
            version: Self.version,
            timestamp: Date().timeIntervalSince1970.rounded()
        )
    }
}

extension AppBackupProvider {
    enum CodingError: Error {
        case invalidPassword
        case emptyParameters
        case unsupportedAccountType
    }
}
