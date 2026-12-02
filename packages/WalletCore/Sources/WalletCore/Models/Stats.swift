import MarketKit

public struct StatPage: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let aboutApp = StatPage(rawValue: "about_app")
    public static let accountExtendedPrivateKey = StatPage(rawValue: "account_extended_private_key")
    public static let accountExtendedPublicKey = StatPage(rawValue: "account_extended_public_key")
    public static let addressChecker = StatPage(rawValue: "address_checker")
    public static let addToken = StatPage(rawValue: "add_token")
    public static let addWallet = StatPage(rawValue: "add_wallet")
    public static let advancedSearch = StatPage(rawValue: "advanced_search")
    public static let advancedSearchResults = StatPage(rawValue: "advanced_search_results")
    public static let appStatus = StatPage(rawValue: "app_status")
    public static let appearance = StatPage(rawValue: "appearance")
    public static let backupManager = StatPage(rawValue: "backup_manager")
    public static let backupRequired = StatPage(rawValue: "backup_required")
    public static let balance = StatPage(rawValue: "balance")
    public static let baseCurrency = StatPage(rawValue: "base_currency")
    public static let bip32RootKey = StatPage(rawValue: "bip32_root_key")
    public static let birthdayInput = StatPage(rawValue: "birthday_input")
    public static let blockchainSettings = StatPage(rawValue: "blockchain_settings")
    public static let blockchainSettingsBtc = StatPage(rawValue: "blockchain_settings_btc")
    public static let blockchainSettingsEvm = StatPage(rawValue: "blockchain_settings_evm")
    public static let blockchainSettingsEvmAdd = StatPage(rawValue: "blockchain_settings_evm_add")
    public static let blockchainSettingsMonero = StatPage(rawValue: "blockchain_settings_monero")
    public static let blockchainSettingsMoneroAdd = StatPage(rawValue: "blockchain_settings_monero_add")
    public static let blockchainSettingsZano = StatPage(rawValue: "blockchain_settings_zano")
    public static let blockchainSettingsZanoAdd = StatPage(rawValue: "blockchain_settings_zano_add")
    public static let blockchainSettingsZcash = StatPage(rawValue: "blockchain_settings_zcash")
    public static let blockchainSettingsZcashAdd = StatPage(rawValue: "blockchain_settings_zcash_add")
    public static let blockchainSettingsXrp = StatPage(rawValue: "blockchain_settings_xrp")
    public static let blockchainSettingsTron = StatPage(rawValue: "blockchain_settings_tron")
    public static let blockchainSettingsTronAdd = StatPage(rawValue: "blockchain_settings_tron_add")
    public static let checkAddress = StatPage(rawValue: "check_address")
    public static let cloudBackup = StatPage(rawValue: "cloud_backup")
    public static let coinAnalytics = StatPage(rawValue: "coin_analytics")
    public static let coinAnalyticsActiveAddresses = StatPage(rawValue: "coin_analytics_active_addresses")
    public static let coinAnalyticsCexVolume = StatPage(rawValue: "coin_analytics_cex_volume")
    public static let coinAnalyticsDexLiquidity = StatPage(rawValue: "coin_analytics_dex_liquidity")
    public static let coinAnalyticsDexVolume = StatPage(rawValue: "coin_analytics_dex_volume")
    public static let coinAnalyticsTvl = StatPage(rawValue: "coin_analytics_tvl")
    public static let coinAnalyticsTxCount = StatPage(rawValue: "coin_analytics_tx_count")
    public static let coinCategory = StatPage(rawValue: "coin_category")
    public static let coinManager = StatPage(rawValue: "coin_manager")
    public static let coinMarkets = StatPage(rawValue: "coin_markets")
    public static let coinOverview = StatPage(rawValue: "coin_overview")
    public static let coinPage = StatPage(rawValue: "coin_page")
    public static let coinRankAddress = StatPage(rawValue: "coin_rank_address")
    public static let coinRankCexVolume = StatPage(rawValue: "coin_rank_cex_volume")
    public static let coinRankDexLiquidity = StatPage(rawValue: "coin_rank_dex_liquidity")
    public static let coinRankDexVolume = StatPage(rawValue: "coin_rank_dex_volume")
    public static let coinRankFee = StatPage(rawValue: "coin_rank_fee")
    public static let coinRankHolders = StatPage(rawValue: "coin_rank_holders")
    public static let coinRankRevenue = StatPage(rawValue: "coin_rank_revenue")
    public static let coinRankTxCount = StatPage(rawValue: "coin_rank_tx_count")
    public static let contactAddToExisting = StatPage(rawValue: "contact_add_to_existing")
    public static let contactNew = StatPage(rawValue: "contact_new")
    public static let contacts = StatPage(rawValue: "contacts")
    public static let contactUs = StatPage(rawValue: "contact_us")
    public static let deepLink = StatPage(rawValue: "deep_link")
    public static let donate = StatPage(rawValue: "donate")
    public static let donateAddressList = StatPage(rawValue: "donate_address_list")
    public static let doubleSpend = StatPage(rawValue: "double_spend")
    public static let evmAddress = StatPage(rawValue: "evm_address")
    public static let evmPrivateKey = StatPage(rawValue: "evm_private_key")
    public static let tronPrivateKey = StatPage(rawValue: "tron_private_key")
    public static let exportFull = StatPage(rawValue: "export_full")
    public static let exportFullToCloud = StatPage(rawValue: "export_full_to_cloud")
    public static let exportFullToFiles = StatPage(rawValue: "export_full_to_files")
    public static let externalBlockExplorer = StatPage(rawValue: "external_block_explorer")
    public static let externalCoinWebsite = StatPage(rawValue: "external_coin_website")
    public static let externalCoinWhitePaper = StatPage(rawValue: "external_coin_white_paper")
    public static let externalCompanyWebsite = StatPage(rawValue: "external_company_website")
    public static let externalDapp = StatPage(rawValue: "external_dapp")
    public static let externalGithub = StatPage(rawValue: "external_github")
    public static let externalMarketPair = StatPage(rawValue: "external_market_pair")
    public static let externalNews = StatPage(rawValue: "external_news")
    public static let externalReddit = StatPage(rawValue: "external_reddit")
    public static let externalTelegram = StatPage(rawValue: "external_telegram")
    public static let externalTwitter = StatPage(rawValue: "external_twitter")
    public static let externalWebsite = StatPage(rawValue: "external_website")
    public static let faq = StatPage(rawValue: "faq")
    public static let globalMetricsDefiCap = StatPage(rawValue: "global_metrics_defi_cap")
    public static let globalMetricsMarketCap = StatPage(rawValue: "global_metrics_market_cap")
    public static let globalMetricsTvlInDefi = StatPage(rawValue: "global_metrics_tvl_in_defi")
    public static let globalMetricsEtf = StatPage(rawValue: "global_metrics_etf")
    public static let globalMetricsVolume = StatPage(rawValue: "global_metrics_volume")
    public static let guide = StatPage(rawValue: "guide")
    public static let importFull = StatPage(rawValue: "import_full")
    public static let importFullFromCloud = StatPage(rawValue: "import_full_from_cloud")
    public static let importFullFromFiles = StatPage(rawValue: "import_full_from_files")
    public static let importWallet = StatPage(rawValue: "import_wallet")
    public static let importWalletFromCloud = StatPage(rawValue: "import_wallet_from_cloud")
    public static let importWalletFromExchangeWallet = StatPage(rawValue: "import_wallet_from_exchange_wallet")
    public static let importWalletFromFiles = StatPage(rawValue: "import_wallet_from_files")
    public static let importWalletFromKey = StatPage(rawValue: "import_wallet_from_key")
    public static let importWalletFromKeyAdvanced = StatPage(rawValue: "import_wallet_from_key_advanced")
    public static let importWalletNonStandard = StatPage(rawValue: "import_wallet_non_standard")
    public static let importWalletPasskey = StatPage(rawValue: "import_wallet_passkey")
    public static let indicators = StatPage(rawValue: "indicators")
    public static let info = StatPage(rawValue: "info")
    public static let language = StatPage(rawValue: "language")
    public static let main = StatPage(rawValue: "main")
    public static let manageWallet = StatPage(rawValue: "manage_wallet")
    public static let manageWallets = StatPage(rawValue: "manage_wallets")
    public static let manualBackup = StatPage(rawValue: "manual_backup")
    public static let marketOverview = StatPage(rawValue: "market_overview")
    public static let markets = StatPage(rawValue: "markets")
    public static let marketSearch = StatPage(rawValue: "market_search")
    public static let marketSector = StatPage(rawValue: "market_sector")
    public static let marketTvl = StatPage(rawValue: "market_tvl")
    public static let moneroPrivateKeys = StatPage(rawValue: "monero_private_keys")
    public static let moneroPublicKeys = StatPage(rawValue: "monero_public_keys")
    public static let news = StatPage(rawValue: "news")
    public static let newWallet = StatPage(rawValue: "new_wallet")
    public static let newWalletAdvanced = StatPage(rawValue: "new_wallet_advanced")
    public static let newWalletPasskey = StatPage(rawValue: "new_wallet_passkey")
    public static let performance = StatPage(rawValue: "performance_selector")
    public static let privacy = StatPage(rawValue: "privacy")
    public static let privateKeys = StatPage(rawValue: "private_keys")
    public static let publicKeys = StatPage(rawValue: "public_keys")
    public static let purchaseList = StatPage(rawValue: "purchase_list")
    public static let purchaseSelector = StatPage(rawValue: "purchase_selector")
    public static let rateUs = StatPage(rawValue: "rate_us")
    public static let receive = StatPage(rawValue: "receive")
    public static let receiveTokenList = StatPage(rawValue: "receive_token_list")
    public static let recoveryPhrase = StatPage(rawValue: "recovery_phrase")
    public static let resend = StatPage(rawValue: "resend")
    public static let restoreSelect = StatPage(rawValue: "restore_select")
    public static let scanQrCode = StatPage(rawValue: "scan_qr_code")
    public static let sector = StatPage(rawValue: "sector")
    public static let security = StatPage(rawValue: "security")
    public static let send = StatPage(rawValue: "send")
    public static let sendConfirmation = StatPage(rawValue: "send_confirmation")
    public static let sendTokenList = StatPage(rawValue: "send_token_list")
    public static let settings = StatPage(rawValue: "settings")
    public static let stellarSecretKey = StatPage(rawValue: "stellar_secret_key")
    public static let subscription = StatPage(rawValue: "subscription")
    public static let swap = StatPage(rawValue: "swap")
    public static let switchWallet = StatPage(rawValue: "switch_wallet")
    public static let tellFriends = StatPage(rawValue: "tell_friends")
    public static let terms = StatPage(rawValue: "terms")
    public static let tokenPage = StatPage(rawValue: "token_page")
    public static let topCoins = StatPage(rawValue: "top_coins")
    public static let topMarketPairs = StatPage(rawValue: "top_market_pairs")
    public static let topPlatform = StatPage(rawValue: "top_platform")
    public static let topPlatforms = StatPage(rawValue: "top_platforms")
    public static let transactionFilter = StatPage(rawValue: "transaction_filter")
    public static let transactionInfo = StatPage(rawValue: "transaction_info")
    public static let transactions = StatPage(rawValue: "transactions")
    public static let unlinkWallet = StatPage(rawValue: "unlink_wallet")
    public static let vault = StatPage(rawValue: "vault")
    public static let vaults = StatPage(rawValue: "vaults")
    public static let vipSupport = StatPage(rawValue: "vip_support")
    public static let walletConnect = StatPage(rawValue: "wallet_connect")
    public static let walletConnectRequest = StatPage(rawValue: "wallet_connect_request")
    public static let walletConnectSession = StatPage(rawValue: "wallet_connect_session")
    public static let watchlist = StatPage(rawValue: "watchlist")
    public static let watchWallet = StatPage(rawValue: "watch_wallet")
    public static let whatsNews = StatPage(rawValue: "whats_news")
    public static let widget = StatPage(rawValue: "widget")
    public static let zcashViewingKey = StatPage(rawValue: "zcash_viewing_key")
}

public enum StatSection: String {
    case addressFrom = "address_from"
    case addressRecipient = "address_recipient"
    case addressSpender = "address_spender"
    case addressTo = "address_to"
    case coins
    case deepLink = "deep_link"
    case input
    case news
    case pairs
    case sectors
    case platforms
    case popular
    case recent
    case searchResults = "search_results"
    case status
    case timeLock = "time_lock"
    case topGainers = "top_gainers"
    case topLosers = "top_losers"
    case topPlatforms = "top_platforms"
    case qrScan = "qr_scan"
    case vaults
    case watchlist
}

public enum StatEvent {
    case add(entity: StatEntity)
    case addEvmSource(chainUid: String)
    case addMoneroNode(chainUid: String)
    case addZanoNode(chainUid: String)
    case addZcashNode(chainUid: String)
    case addTronRpcSource(chainUid: String)
    case addToken(token: Token)
    case addToWallet
    case addToWatchlist(coinUid: String)
    case amountRounding(use: Bool)
    case recentlySent(show: Bool)
    case approveRequest(chainUid: String)
    case cancel
    case clear(entity: StatEntity)
    case connect, reconnect, disconnect, reject
    case copy(entity: StatEntity)
    case copyAddress(chainUid: String)
    case createWallet(walletType: String)
    case delete(entity: StatEntity)
    case deleteCustomEvmSource(chainUid: String)
    case deleteCustomMoneroNode(chainUid: String)
    case deleteCustomZanoNode(chainUid: String)
    case deleteCustomZcashNode(chainUid: String)
    case deleteCustomTronRpcSource(chainUid: String)
    case disableToken(token: Token)
    case edit(entity: StatEntity)
    case enableToken(token: Token)
    case exportFull
    case hideBalanceButtons(hide: Bool)
    case importWallet(walletType: String)
    case importFull
    case open(page: StatPage)
    case openArticle(relativeUrl: String)
    case openBlockchainSettingsBtc(chainUid: String)
    case openBlockchainSettingsEvm(chainUid: String)
    case openBlockchainSettingsMonero
    case openBlockchainSettingsZano
    case openBlockchainSettingsZcash
    case openBlockchainSettingsXrp
    case openBlockchainSettingsTron
    case openBlockchainSettingsEvmAdd(chainUid: String)
    case openBlockchainSettingsMoneroAdd(chainUid: String)
    case openBlockchainSettingsZanoAdd(chainUid: String)
    case openBlockchainSettingsZcashAdd(chainUid: String)
    case openBlockchainSettingsTronAdd(chainUid: String)
    case openCategory(categoryUid: String)
    case openCoin(coinUid: String)
    case openPlatform(chainUid: String)
    case openPremium(from: StatPremiumTrigger)
    case openReceive(token: Token)
    case openResend(chainUid: String, type: String)
    case openSector(sectorUid: String)
    case openSend(token: Token)
    case openSendTokenList(coinUid: String?, chainUid: String?)
    case openTokenInfo(token: Token)
    case openTokenPage(wallet: Wallet)
    case paste(entity: StatEntity)
    case recipientCheck(enabled: Bool)
    case refresh
    case rejectRequest(chainUid: String)
    case removeAmount
    case removeFromWallet
    case removeFromWatchlist(coinUid: String)
    case scanQr(entity: StatEntity)
    case select(entity: StatEntity)
    case selectAppIcon(iconUid: String)
    case selectBalanceConversion(coinUid: String)
    case selectBalanceValue(type: String)
    case selectLaunchScreen(type: String)
    case selectTheme(type: String)
    case setAmount
    case share(entity: StatEntity)
    case showMarketsTab(shown: Bool)
    case showSignals(shown: Bool)
    case subscribe
    case subscribePremium(from: StatPremiumTrigger)
    case switchBaseCurrency(code: String)
    case switchBlockchains(uids: [String])
    case switchBtcSource(chainUid: String, type: BtcRestoreMode)
    case switchChartPeriod(period: StatPeriod)
    case switchEvmSource(chainUid: String, name: String)
    case switchField(field: StatField)
    case switchMoneroNode(chainUid: String, name: String)
    case switchZanoNode(chainUid: String, name: String)
    case switchZcashNode(chainUid: String, name: String)
    case switchXrpNode(chainUid: String, name: String)
    case switchTronRpcSource(chainUid: String, name: String)
    case switchMarketTypeFilter(type: String)
    case switchFilterType(type: String)
    case switchLanguage(language: String)
    case switchMarketTop(marketTop: StatMarketTop)
    case switchPeriod(period: StatPeriod)
    case switchPriceChangeMode(mode: PriceChangeMode)
    case switchSortType(sortType: StatSortType)
    case switchTab(tab: StatTab)
    case switchTvlChain(chain: String)
    case toggleBalanceHidden
    case toggleConversionCoin
    case toggleHidden
    case toggleIndicators(shown: Bool)
    case togglePrice
    case toggleSortDirection
    case toggleTvlField(field: String)
    case walletConnectPair
    case watchWallet(walletType: String)
    /// An event a chain package defines; its name and params are sent as given.
    case custom(name: String, params: [StatParam: Any]?)

    var name: String {
        switch self {
        case .add, .addToken: return "add"
        case .addEvmSource: return "add_evm_source"
        case .addMoneroNode: return "add_monero_node"
        case .addZanoNode: return "add_zano_node"
        case .addZcashNode: return "add_zcash_node"
        case .addTronRpcSource: return "add_tron_rpc_source"
        case .addToWallet: return "add_to_wallet"
        case .addToWatchlist: return "add_to_watchlist"
        case .amountRounding: return "use_amount_rounding"
        case .recentlySent: return "show_recently_sent"
        case .approveRequest: return "approve_request"
        case .cancel: return "cancel"
        case .clear: return "clear"
        case .connect: return "connect"
        case .copy, .copyAddress: return "copy"
        case .createWallet: return "create_wallet"
        case .delete: return "delete"
        case .deleteCustomEvmSource: return "delete_custom_evm_source"
        case .deleteCustomMoneroNode: return "delete_custom_monero_node"
        case .deleteCustomZanoNode: return "delete_custom_zano_node"
        case .deleteCustomZcashNode: return "delete_custom_zcash_node"
        case .deleteCustomTronRpcSource: return "delete_custom_tron_rpc_source"
        case .disableToken: return "disable_token"
        case .disconnect: return "disconnect"
        case .edit: return "edit"
        case .enableToken: return "enable_token"
        case .exportFull: return "export_full"
        case .hideBalanceButtons: return "hide_balance_buttons"
        case .importFull: return "import_full"
        case .importWallet: return "import_wallet"
        case .open, .openCategory, .openCoin, .openPlatform, .openReceive, .openResend, .openSector, .openSend, .openSendTokenList, .openTokenPage,
             .openBlockchainSettingsBtc, .openBlockchainSettingsEvm, .openBlockchainSettingsMonero, .openBlockchainSettingsZano, .openBlockchainSettingsZcash, .openBlockchainSettingsXrp, .openBlockchainSettingsTron,
             .openBlockchainSettingsEvmAdd, .openBlockchainSettingsMoneroAdd, .openBlockchainSettingsZanoAdd, .openBlockchainSettingsZcashAdd, .openBlockchainSettingsTronAdd: return "open_page"
        case .openPremium: return "open_premium_from"
        case .openTokenInfo: return "open_token_info"
        case .paste: return "paste"
        case .recipientCheck: return "recipient_check"
        case .reconnect: return "reconnect"
        case .refresh: return "refresh"
        case .reject: return "disconnect"
        case .rejectRequest: return "reject_request"
        case .removeAmount: return "remove_amount"
        case .removeFromWallet: return "remove_from_wallet"
        case .removeFromWatchlist: return "remove_from_watchlist"
        case .scanQr: return "scan_qr"
        case .select: return "select"
        case .selectAppIcon: return "select_app_icon"
        case .openArticle: return "open_article"
        case .selectBalanceConversion: return "select_balance_conversion"
        case .selectBalanceValue: return "select_balance_value"
        case .selectLaunchScreen: return "select_launch_screen"
        case .selectTheme: return "select_theme"
        case .setAmount: return "set_amount"
        case .share: return "share"
        case .showMarketsTab: return "show_markets_tab"
        case .showSignals: return "show_signals"
        case .subscribe: return "subscribe"
        case .subscribePremium: return "subscribe_premium_from"
        case .switchBaseCurrency: return "switch_base_currency"
        case .switchBlockchains: return "switch_blockchains"
        case .switchBtcSource: return "switch_btc_source"
        case .switchChartPeriod: return "switch_chart_period"
        case .switchEvmSource: return "switch_evm_source"
        case .switchMoneroNode: return "switch_monero_node"
        case .switchZanoNode: return "switch_zano_node"
        case .switchZcashNode: return "switch_zcash_node"
        case .switchXrpNode: return "switch_xrp_node"
        case .switchTronRpcSource: return "switch_tron_rpc_source"
        case .switchField: return "switch_field"
        case .switchFilterType: return "switch_filter_type"
        case .switchMarketTypeFilter: return "switch_market_type_filter"
        case .switchLanguage: return "switch_language"
        case .switchMarketTop: return "switch_market_top"
        case .switchPeriod: return "switch_period"
        case .switchPriceChangeMode: return "switch_price_change_mode"
        case .switchSortType: return "switch_sort_type"
        case .switchTab: return "switch_tab"
        case .switchTvlChain: return "switch_tvl_chain"
        case .toggleBalanceHidden: return "toggle_balance_hidden"
        case .toggleConversionCoin: return "toggle_conversion_coin"
        case .toggleHidden: return "toggle_hidden"
        case .toggleIndicators: return "toggle_indicators"
        case .togglePrice: return "toggle_price"
        case .toggleSortDirection: return "toggle_sort_direction"
        case .toggleTvlField: return "toggle_tvl_field"
        case .walletConnectPair: return "wallet_connect_pair"
        case .watchWallet: return "watch_wallet"
        case let .custom(name, _): return name
        }
    }

    var params: [StatParam: Any]? {
        switch self {
        case let .add(entity): return [.entity: entity.rawValue]
        case let .addEvmSource(chainUid): return [.chainUid: chainUid]
        case let .addToken(token): return params(token: token).merging([.entity: StatEntity.token.rawValue]) { $1 }
        case let .addToWatchlist(coinUid): return [.coinUid: coinUid]
        case let .amountRounding(use): return [.use: use]
        case let .recentlySent(shown): return [.shown: shown]
        case let .approveRequest(chainUid): return [.chainUid: chainUid]
        case let .clear(entity): return [.entity: entity.rawValue]
        case let .copy(entity): return [.entity: entity.rawValue]
        case let .copyAddress(chainUid): return [.entity: StatEntity.address.rawValue, .chainUid: chainUid]
        case let .createWallet(walletType): return [.walletType: walletType]
        case let .delete(entity): return [.entity: entity.rawValue]
        case let .deleteCustomEvmSource(coinUid): return [.page: StatPage.blockchainSettingsEvm.rawValue, .coinUid: coinUid]
        case let .disableToken(token): return params(token: token)
        case let .edit(entity): return [.entity: entity.rawValue]
        case let .enableToken(token): return params(token: token)
        case let .hideBalanceButtons(hide): return [.shown: hide]
        case let .importWallet(walletType): return [.walletType: walletType]
        case let .open(page): return [.page: page.rawValue]
        case let .openBlockchainSettingsBtc(chainUid: chainUid): return [.page: StatPage.blockchainSettingsBtc.rawValue, .chainUid: chainUid]
        case let .openBlockchainSettingsEvm(chainUid: chainUid): return [.page: StatPage.blockchainSettingsEvm.rawValue, .chainUid: chainUid]
        case .openBlockchainSettingsMonero: return [.page: StatPage.blockchainSettingsMonero.rawValue]
        case .openBlockchainSettingsZano: return [.page: StatPage.blockchainSettingsZano.rawValue]
        case .openBlockchainSettingsZcash: return [.page: StatPage.blockchainSettingsZcash.rawValue]
        case .openBlockchainSettingsXrp: return [.page: StatPage.blockchainSettingsXrp.rawValue]
        case .openBlockchainSettingsTron: return [.page: StatPage.blockchainSettingsTron.rawValue]
        case let .openBlockchainSettingsEvmAdd(chainUid: chainUid): return [.page: StatPage.blockchainSettingsEvmAdd.rawValue, .chainUid: chainUid]
        case let .openCategory(categoryUid): return [.page: StatPage.coinCategory.rawValue, .categoryUid: categoryUid]
        case let .openCoin(coinUid): return [.page: StatPage.coinPage.rawValue, .coinUid: coinUid]
        case let .openPremium(trigger): return [.trigger: trigger.rawValue].merging(trialExpired) { $1 }
        case let .openSendTokenList(coinUid, chainUid):
            var params: [StatParam: Any] = [.page: StatPage.sendTokenList.rawValue]
            params[.coinUid] = coinUid
            params[.chainUid] = chainUid
            return params
        case let .selectAppIcon(iconUid): return [.iconUid: iconUid]
        case let .openArticle(relativeUrl): return [.relativeUrl: relativeUrl]
        case let .rejectRequest(chainUid): return [.chainUid: chainUid]
        case let .selectBalanceConversion(coinUid): return [.coinUid: coinUid]
        case let .selectBalanceValue(type): return [.type: type]
        case let .selectLaunchScreen(type): return [.type: type]
        case let .selectTheme(type): return [.type: type]
        case let .openPlatform(chainUid): return [.page: StatPage.topPlatform.rawValue, .chainUid: chainUid]
        case let .openReceive(token): return params(token: token).merging([.page: StatPage.receive.rawValue]) { $1 }
        case let .openResend(chainUid, type): return [.page: StatPage.resend.rawValue, .chainUid: chainUid, .type: type]
        case let .openSector(sectorUid): return [.page: StatPage.sector.rawValue, .sectorUid: sectorUid]
        case let .openSend(token): return params(token: token).merging([.page: StatPage.send.rawValue]) { $1 }
        case let .openTokenPage(wallet):
            var params: [StatParam: Any] = [.page: StatPage.tokenPage.rawValue]
            params.merge(self.params(token: wallet.token)) { $1 }
            return params
        case let .openTokenInfo(token): return params(token: token)
        case let .paste(entity): return [.entity: entity.rawValue]
        case let .recipientCheck(enabled): return [.enabled: enabled]
        case let .removeFromWatchlist(coinUid): return [.coinUid: coinUid]
        case let .scanQr(entity): return [.entity: entity.rawValue]
        case let .select(entity): return [.entity: entity.rawValue]
        case let .share(entity): return [.entity: entity.rawValue]
        case let .showMarketsTab(shown): return [.shown: shown]
        case let .showSignals(shown): return [.shown: shown]
        case let .subscribePremium(trigger): return [.trigger: trigger.rawValue].merging(trialExpired) { $1 }
        case let .switchBaseCurrency(code): return [.currencyCode: code]
        case let .switchBlockchains(uids): return [.uids: uids]
        case let .switchBtcSource(chainUid, type): return [.chainUid: chainUid, .type: type.rawValue]
        case let .switchChartPeriod(period): return [.period: period.rawValue]
        case let .switchEvmSource(chainUid, name): return [.chainUid: chainUid, .type: name]
        case let .switchField(field): return [.field: field.rawValue]
        case let .switchFilterType(type): return [.type: type]
        case let .switchMarketTypeFilter(type): return [.type: type]
        case let .switchLanguage(language): return [.language: language]
        case let .switchMarketTop(marketTop): return [.marketTop: marketTop.rawValue]
        case let .switchPeriod(period): return [.period: period.rawValue]
        case let .switchPriceChangeMode(priceChangeMode): return [.changeMode: priceChangeMode.statName]
        case let .switchSortType(sortType): return [.type: sortType.rawValue]
        case let .switchTab(tab): return [.tab: tab.rawValue]
        case let .switchTvlChain(chain): return [.tvlChain: chain]
        case let .toggleIndicators(shown): return [.shown: shown]
        case let .toggleTvlField(field): return [.field: field]
        case let .watchWallet(walletType): return [.walletType: walletType]
        case let .custom(_, params): return params
        default: return nil
        }
    }

    private func params(token: Token) -> [StatParam: Any] {
        var params: [StatParam: Any] = [.coinUid: token.coin.uid, .chainUid: token.blockchainType.uid]
        params[.derivation] = token.type.derivation?.rawValue
        params[.bitcoinCashCoinType] = token.type.bitcoinCashCoinType?.rawValue
        return params
    }

    private var trialExpired: [StatParam: Any] {
        var params: [StatParam: Any] = [:]
        if Core.shared.purchaseManager.introductoryOfferType == .none {
            params[.status] = "trial_expired"
        }
        return params
    }
}

public struct StatParam: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let assetId = StatParam(rawValue: "asset_id")
    public static let bitcoinCashCoinType = StatParam(rawValue: "bitcoin_cash_coin_type")
    public static let categoryUid = StatParam(rawValue: "category_uid")
    public static let chainUid = StatParam(rawValue: "chain_uid")
    public static let currencyCode = StatParam(rawValue: "currency_code")
    public static let coinUid = StatParam(rawValue: "coin_uid")
    public static let derivation = StatParam(rawValue: "derivation")
    public static let enabled = StatParam(rawValue: "enabled")
    public static let entity = StatParam(rawValue: "entity")
    public static let field = StatParam(rawValue: "field")
    public static let hide = StatParam(rawValue: "hide")
    public static let iconUid = StatParam(rawValue: "icon_uid")
    public static let language = StatParam(rawValue: "language")
    public static let marketTop = StatParam(rawValue: "market_top")
    public static let page = StatParam(rawValue: "page")
    public static let period = StatParam(rawValue: "period")
    public static let changeMode = StatParam(rawValue: "change_mode")
    public static let relativeUrl = StatParam(rawValue: "relative_url")
    public static let sectorUid = StatParam(rawValue: "sector_uid")
    public static let shown = StatParam(rawValue: "shown")
    public static let status = StatParam(rawValue: "status")
    public static let tab = StatParam(rawValue: "tab")
    public static let trigger = StatParam(rawValue: "trigger")
    public static let tvlChain = StatParam(rawValue: "tvl_chain")
    public static let type = StatParam(rawValue: "type")
    public static let use = StatParam(rawValue: "use")
    public static let uids = StatParam(rawValue: "uids")
    public static let walletType = StatParam(rawValue: "wallet_type")
}

public enum StatPremiumTrigger: String {
    case activeAddresses = "active_addresses"
    case banner
    case blockchains
    case dexLiquidity = "dex_liquidity"
    case dexVolume = "dex_volume"
    case disableAddressChecker = "disable_address_checker"
    case filter
    case getPremium = "get_premium"
    case goodCexVolume = "good_cex_volume"
    case goodDexVolume = "good_dex_volume"
    case goodDistribution = "good_distribution"
    case holders
    case issueBlockchains = "issue_blockchains"
    case listedOnTopExchanges = "listed_on_top_exchanges"
    case other
    case outperformedBnb = "outperformed_bnb"
    case outperformedBtc = "outperformed_btc"
    case outperformedEth = "outperformed_eth"
    case outperformedGold = "outperformed_gold"
    case outperformedSp500 = "outperformed_sp500"
    case periodChange = "period_change"
    case priceChange = "price_change"
    case priceCloseTo = "price_close_to"
    case pricePeriod = "price_period"
    case projectFee = "project_fee"
    case projectRevenue = "project_revenue"
    case sectors
    case sortBy = "sort_by"
    case swapQuoteSelect = "swap_quote_select"
    case timePeriod = "time_period"
    case tokenChange = "token_change"
    case tradingAssistant = "trading_assistant"
    case tradingSignal = "trading_signal"
    case transactionCount = "transaction_count"
    case unlock
    case vault
    case vipSupport = "vip_support"
}

public enum StatTab: String {
    case markets, balance, transactions, settings
    case coins, overview, news, pairs, platforms, watchlist, sectors, vaults
    case analytics
    case all, swap
    case privateSend = "private_send", crossPay = "cross_pay"
}

public enum StatSortType: String {
    case balance
    case name
    case priceChange = "price_change"

    case manual
    case highestCap = "highest_cap"
    case lowestCap = "lowest_cap"
    case highestVolume = "highest_volume"
    case lowestVolume = "lowest_volume"
    case topGainers = "top_gainers"
    case topLosers = "top_losers"

    case highestAssets = "highest_assets"
    case lowestAssets = "lowest_assets"
    case inflow
    case outflow

    case highestApy = "highest_apy"
    case highestTvl = "highest_tvl"
}

public enum StatPeriod: String {
    case hour24 = "24h"
    case day1 = "1d"
    case week1 = "1w"
    case week2 = "2w"
    case month1 = "1m"
    case month3 = "3m"
    case month6 = "6m"
    case year1 = "1y"
    case year2 = "2y"
    case year3 = "3y"
    case year4 = "4y"
    case year5 = "5y"
    case all
}

public enum StatField: String {
    case marketCap = "market_cap"
    case volume
    case price
}

public enum StatMarketTop: String {
    case top100
    case top200
    case top300
    case top500
    case top1000
    case top1500
    case top2000
    case top2500
}

public enum StatEntity: String {
    case account
    case address
    case all
    case blockchain
    case cloudBackup = "cloud_backup"
    case contractAddress = "contract_address"
    case derivation
    case evmAddress = "evm_address"
    case evmPrivateKey = "evm_private_key"
    case tronPrivateKey = "tron_private_key"
    case key
    case viewKey = "view_key"
    case height
    case passphrase
    case receiveAddress = "receive_address"
    case recoveryPhrase = "recovery_phrase"
    case session
    case status
    case stellarSecretKey = "stellar_secret_key"
    case token
    case transactionId = "transaction_id"
    case wallet
    case walletConnectPair = "wallet_connect_pair"
    case walletName = "wallet_name"
    case moneroKey = "monero_key"
    case moneroKeyType = "monero_key_type"
    case zcashViewingKey = "zcash_viewing_key"
}
