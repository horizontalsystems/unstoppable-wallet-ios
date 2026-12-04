import Chart
import Foundation

class SettingsBackup: Codable {
    let evmSyncSources: EvmSyncSourceManager.SyncSourceBackup
    var moneroNodes: MoneroNodeManager.NodeBackup
    var zanoNodes: ZanoNodeManager.NodeBackup
    var zcashEndpoints: ZcashNodeManager.NodeBackup
    let thorChainEndpoint: ThorChainEndpointManager.EndpointBackup
    let btcModes: [BtcBlockchainManager.BtcRestoreModeBackup]

    let remoteContactsSync: Bool?
    let swapProviders: [DefaultProvider]
    let chartIndicators: ChartIndicatorsRepository.BackupIndicators
    let indicatorsShown: Bool
    let currentLanguage: String
    let baseCurrency: String

    let mode: ThemeMode
    let showMarketTab: Bool
    let priceChangeMode: PriceChangeMode
    let launchScreen: LaunchScreen
    let conversionTokenQueryId: String?
    let balanceHideButtons: Bool
    let balancePrimaryValue: BalancePrimaryValue
    let balanceAutoHide: Bool
    let appIcon: String

    /// The sections plugins own (`SettingsBackupCapability`), in their file form, by key: every key of the JSON that is
    /// not one of `CodingKeys`, written back as read.
    let pluginSections: [String: BackupJsonValue]

    enum CodingKeys: String, CodingKey {
        case evmSyncSources = "evm_sync_sources"
        case moneroNodes = "monero_nodes"
        case zanoNodes = "zano_nodes"
        case zcashEndpoints = "zcash_endpoints"
        // Android's key and schema ({blockchain_type_id, name}) — see EndpointBackup
        case thorChainEndpoint = "thorchain_sync_source"
        case btcModes = "btc_modes"
        case remoteContactsSync = "contacts_sync"
        case swapProviders = "swap_providers"
        case chartIndicators = "indicators"
        case indicatorsShown = "indicators_shown"
        case currentLanguage = "language"
        case baseCurrency = "currency"
        case mode = "theme_mode"
        case showMarketTab = "show_market"
        case priceChangeMode = "price_change_mode"
        case launchScreen = "launch_screen"
        case conversionTokenQueryId = "conversion_token_query_id"
        case balanceHideButtons = "balance_hide_buttons"
        case balancePrimaryValue = "balance_primary_value"
        case balanceAutoHide = "balance_auto_hide"
        case appIcon = "app_icon"
    }

    init(
        evmSyncSources: EvmSyncSourceManager.SyncSourceBackup,
        moneroNodes: MoneroNodeManager.NodeBackup,
        zanoNodes: ZanoNodeManager.NodeBackup,
        zcashEndpoints: ZcashNodeManager.NodeBackup,
        thorChainEndpoint: ThorChainEndpointManager.EndpointBackup,
        btcModes: [BtcBlockchainManager.BtcRestoreModeBackup],
        remoteContactsSync: Bool?,
        swapProviders: [DefaultProvider],
        chartIndicators: ChartIndicatorsRepository.BackupIndicators,
        indicatorsShown: Bool,
        currentLanguage: String,
        baseCurrency: String,
        mode: ThemeMode,
        showMarketTab: Bool,
        priceChangeMode: PriceChangeMode,
        launchScreen: LaunchScreen,
        conversionTokenQueryId: String?,
        balanceHideButtons: Bool,
        balancePrimaryValue: BalancePrimaryValue,
        balanceAutoHide: Bool,
        appIcon: String,
        pluginSections: [String: BackupJsonValue] = [:]
    ) {
        self.evmSyncSources = evmSyncSources
        self.moneroNodes = moneroNodes
        self.zanoNodes = zanoNodes
        self.zcashEndpoints = zcashEndpoints
        self.thorChainEndpoint = thorChainEndpoint
        self.btcModes = btcModes
        self.remoteContactsSync = remoteContactsSync
        self.swapProviders = swapProviders
        self.chartIndicators = chartIndicators
        self.indicatorsShown = indicatorsShown
        self.currentLanguage = currentLanguage
        self.baseCurrency = baseCurrency
        self.mode = mode
        self.showMarketTab = showMarketTab
        self.priceChangeMode = priceChangeMode
        self.launchScreen = launchScreen
        self.conversionTokenQueryId = conversionTokenQueryId
        self.balanceHideButtons = balanceHideButtons
        self.balancePrimaryValue = balancePrimaryValue
        self.balanceAutoHide = balanceAutoHide
        self.appIcon = appIcon
        self.pluginSections = pluginSections
    }

    /// Android's Gson omits null fields entirely and the two platforms' key sets are not
    /// identical, so a cross-platform restore must survive any missing key: optionals stay
    /// nil, everything else falls back to the app default instead of failing the whole
    /// FullBackup decode.
    required init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        evmSyncSources = (try? container.decode(EvmSyncSourceManager.SyncSourceBackup.self, forKey: .evmSyncSources)) ?? .init(selected: [], custom: [])
        moneroNodes = (try? container.decode(MoneroNodeManager.NodeBackup.self, forKey: .moneroNodes)) ?? .init(selected: [], custom: [])
        zanoNodes = (try? container.decode(ZanoNodeManager.NodeBackup.self, forKey: .zanoNodes)) ?? .init(selected: [], custom: [])
        zcashEndpoints = (try? container.decode(ZcashNodeManager.NodeBackup.self, forKey: .zcashEndpoints)) ?? .init(selected: [], custom: [], autoSelect: nil)
        thorChainEndpoint = (try? container.decode(ThorChainEndpointManager.EndpointBackup.self, forKey: .thorChainEndpoint)) ?? .init(familyId: nil)
        btcModes = (try? container.decode([BtcBlockchainManager.BtcRestoreModeBackup].self, forKey: .btcModes)) ?? []
        remoteContactsSync = try? container.decode(Bool.self, forKey: .remoteContactsSync)
        swapProviders = (try? container.decode([DefaultProvider].self, forKey: .swapProviders)) ?? []
        chartIndicators = (try? container.decode(ChartIndicatorsRepository.BackupIndicators.self, forKey: .chartIndicators)) ?? .init(ma: [], rsi: [], macd: [])
        indicatorsShown = (try? container.decode(Bool.self, forKey: .indicatorsShown)) ?? true
        currentLanguage = (try? container.decode(String.self, forKey: .currentLanguage)) ?? "en"
        baseCurrency = (try? container.decode(String.self, forKey: .baseCurrency)) ?? CurrencyManager.defaultCurrencyCode
        mode = (try? container.decode(ThemeMode.self, forKey: .mode)) ?? ThemeManager.defaultThemeMode
        showMarketTab = (try? container.decode(Bool.self, forKey: .showMarketTab)) ?? LaunchScreenManager.defaultShowMarket
        priceChangeMode = (try? container.decode(PriceChangeMode.self, forKey: .priceChangeMode)) ?? PriceChangeModeManager.defaultPriceChangeMode
        launchScreen = (try? container.decode(LaunchScreen.self, forKey: .launchScreen)) ?? LaunchScreenManager.defaultLaunchScreen
        conversionTokenQueryId = try container.decodeIfPresent(String.self, forKey: .conversionTokenQueryId)
        balanceHideButtons = (try? container.decode(Bool.self, forKey: .balanceHideButtons)) ?? WalletButtonHiddenManager.defaultButtonHidden
        balancePrimaryValue = (try? container.decode(BalancePrimaryValue.self, forKey: .balancePrimaryValue)) ?? AppSettingManager.defaultBalancePrimaryValue
        balanceAutoHide = (try? container.decode(Bool.self, forKey: .balanceAutoHide)) ?? false
        appIcon = (try? container.decode(String.self, forKey: .appIcon)) ?? AppIconManager.defaultAppIcon.title

        let sectionContainer = try decoder.container(keyedBy: SectionKey.self)
        var pluginSections = [String: BackupJsonValue]()
        for key in sectionContainer.allKeys where CodingKeys(stringValue: key.stringValue) == nil {
            pluginSections[key.stringValue] = try? sectionContainer.decode(BackupJsonValue.self, forKey: key)
        }
        self.pluginSections = pluginSections
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(evmSyncSources, forKey: .evmSyncSources)
        try container.encode(moneroNodes, forKey: .moneroNodes)
        try container.encode(zanoNodes, forKey: .zanoNodes)
        try container.encode(zcashEndpoints, forKey: .zcashEndpoints)
        try container.encode(thorChainEndpoint, forKey: .thorChainEndpoint)
        try container.encode(btcModes, forKey: .btcModes)
        try container.encodeIfPresent(remoteContactsSync, forKey: .remoteContactsSync)
        try container.encode(swapProviders, forKey: .swapProviders)
        try container.encode(chartIndicators, forKey: .chartIndicators)
        try container.encode(indicatorsShown, forKey: .indicatorsShown)
        try container.encode(currentLanguage, forKey: .currentLanguage)
        try container.encode(baseCurrency, forKey: .baseCurrency)
        try container.encode(mode, forKey: .mode)
        try container.encode(showMarketTab, forKey: .showMarketTab)
        try container.encode(priceChangeMode, forKey: .priceChangeMode)
        try container.encode(launchScreen, forKey: .launchScreen)
        if let conversionTokenQueryId {
            try container.encode(conversionTokenQueryId, forKey: .conversionTokenQueryId)
        } else {
            try container.encodeNil(forKey: .conversionTokenQueryId)
        }
        try container.encode(balanceHideButtons, forKey: .balanceHideButtons)
        try container.encode(balancePrimaryValue, forKey: .balancePrimaryValue)
        try container.encode(balanceAutoHide, forKey: .balanceAutoHide)
        try container.encode(appIcon, forKey: .appIcon)

        var sectionContainer = encoder.container(keyedBy: SectionKey.self)
        for (key, section) in pluginSections {
            try sectionContainer.encode(section, forKey: SectionKey(key))
        }
    }

    func withEncryptedCustom(
        evmSyncSources: EvmSyncSourceManager.SyncSourceBackup,
        moneroNodes: MoneroNodeManager.NodeBackup,
        zanoNodes: ZanoNodeManager.NodeBackup,
        zcashEndpoints: ZcashNodeManager.NodeBackup,
        pluginSections: [String: BackupJsonValue]
    ) -> SettingsBackup {
        SettingsBackup(
            evmSyncSources: evmSyncSources,
            moneroNodes: moneroNodes,
            zanoNodes: zanoNodes,
            zcashEndpoints: zcashEndpoints,
            thorChainEndpoint: thorChainEndpoint,
            btcModes: btcModes,
            remoteContactsSync: remoteContactsSync,
            swapProviders: swapProviders,
            chartIndicators: chartIndicators,
            indicatorsShown: indicatorsShown,
            currentLanguage: currentLanguage,
            baseCurrency: baseCurrency,
            mode: mode,
            showMarketTab: showMarketTab,
            priceChangeMode: priceChangeMode,
            launchScreen: launchScreen,
            conversionTokenQueryId: conversionTokenQueryId,
            balanceHideButtons: balanceHideButtons,
            balancePrimaryValue: balancePrimaryValue,
            balanceAutoHide: balanceAutoHide,
            appIcon: appIcon,
            pluginSections: self.pluginSections.merging(pluginSections) { $1 }
        )
    }
}

extension SettingsBackup {
    /// The key of a plugin's section.
    struct SectionKey: CodingKey {
        let stringValue: String

        init(_ stringValue: String) {
            self.stringValue = stringValue
        }

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        var intValue: Int? {
            nil
        }

        init?(intValue _: Int) {
            nil
        }
    }

    struct DefaultProvider: Codable {
        let blockchainTypeId: String
        let provider: String

        enum CodingKeys: String, CodingKey {
            case blockchainTypeId = "blockchain_type_id"
            case provider
        }
    }
}
