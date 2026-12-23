/// Identifiers UI tests select by. The names are shared with the Android app's `TestTags`:
/// the same strings, in snake_case on purpose. The rules for naming and adding a control are in `docs/test-identifiers.md`.
public enum TestTags {
    static let introCreateWallet = "intro_create_wallet"
    static let introAddExistingWallet = "intro_add_existing_wallet"
    static let introAgreement = "intro_agreement"

    static let sheetClose = "sheet_close"
    static let syncErrorRetry = "sync_error_retry"

    static let onboardingNewWallet = "onboarding_new_wallet"
    static let onboardingExistingWallet = "onboarding_existing_wallet"
    static let onboardingWatchWallet = "onboarding_watch_wallet"
    static let onboardingClose = "onboarding_close"

    static func termsCheck(_ index: Int) -> String {
        "terms_check_\(index)"
    }

    static let termsNext = "terms_next"

    static let createTypeStandard = "create_type_standard"
    static let createTypePasskey = "create_type_passkey"

    static let createNameInput = "create_name_input"
    static let createNameRandom = "create_name_random"
    static let createNameClear = "create_name_clear"
    static let createPassphraseInput = "create_passphrase_input"
    static let createPassphraseEye = "create_passphrase_eye"
    static let createPassphraseConfirmInput = "create_passphrase_confirm_input"
    static let createPassphraseConfirmEye = "create_passphrase_confirm_eye"
    static let createAdvancedOptions = "create_advanced_options"
    static let createMnemonicKind = "create_mnemonic_kind"
    static let createSubmit = "create_submit"

    static let importRecoveryPhrase = "import_recovery_phrase"
    static let importPrivateKey = "import_private_key"
    static let importPasskey = "import_passkey"
    static let importBackupFile = "import_backup_file"

    static let restorePhraseInput = "restore_phrase_input"
    static let restoreNext = "restore_next"
    static let restoreError = "restore_error"
    static let restoreNameInput = "restore_name_input"
    static let restoreNameRandom = "restore_name_random"
    static let restoreNameClear = "restore_name_clear"
    static let restorePhraseScan = "restore_phrase_scan"
    static let restorePhrasePaste = "restore_phrase_paste"
    static let restorePhraseClear = "restore_phrase_clear"
    static let restorePassphraseInput = "restore_passphrase_input"
    static let restorePassphraseEye = "restore_passphrase_eye"
    static let restoreAdvancedOptions = "restore_advanced_options"
    static let restoreWordlist = "restore_wordlist"
    static let restoreKeyNameInput = "restore_key_name_input"
    static let restoreKeyNameRandom = "restore_key_name_random"
    static let restoreKeyNameClear = "restore_key_name_clear"
    static let restoreKeyInput = "restore_key_input"
    static let restoreKeyScan = "restore_key_scan"
    static let restoreKeyPaste = "restore_key_paste"
    static let restoreKeyClear = "restore_key_clear"
    static let restoreFilePasswordInput = "restore_file_password_input"
    static let restoreFilePasswordEye = "restore_file_password_eye"

    static let selectorDone = "selector_done"
    static func selectorSwitch(_ index: Int) -> String {
        "selector_switch_\(index)"
    }

    static func restoreChain(_ blockchainUid: String) -> String {
        "restore_chain_\(blockchainUid)"
    }

    static let restoreSubmit = "restore_submit"

    static let watchInput = "watch_input"
    static let watchSubmit = "watch_submit"
    static let watchNameInput = "watch_name_input"
    static let watchNameRandom = "watch_name_random"
    static let watchNameClear = "watch_name_clear"
    static let watchScan = "watch_scan"
    static let watchPaste = "watch_paste"
    static let watchClear = "watch_clear"
    static let watchViewKeyInput = "watch_view_key_input"
    static let watchViewKeyPaste = "watch_view_key_paste"
    static let watchViewKeyClear = "watch_view_key_clear"

    static func watchChain(_ blockchainUid: String) -> String {
        "watch_chain_\(blockchainUid)"
    }

    static let watchChainsDone = "watch_chains_done"

    static let backupReveal = "backup_reveal"
    static func backupWord(_ number: Int) -> String {
        "backup_word_\(number)"
    }

    static let backupVerify = "backup_verify"
    static let backupNameInput = "backup_name_input"
    static let backupNamePaste = "backup_name_paste"
    static let backupNameClear = "backup_name_clear"
    static let backupPasswordInput = "backup_password_input"
    static let backupPasswordEye = "backup_password_eye"
    static let backupPasswordConfirmInput = "backup_password_confirm_input"
    static let backupPasswordConfirmEye = "backup_password_confirm_eye"

    static func quizPosition(_ index: Int) -> String {
        "quiz_position_\(index)"
    }

    static func quizOption(_ word: String) -> String {
        "quiz_option_\(word)"
    }

    static func pinKey(_ digit: Int) -> String {
        "pin_key_\(digit)"
    }

    static let pinKeyDelete = "pin_key_delete"
    static let pinKeyBiometry = "pin_key_biometry"
    static let pinTitle = "pin_title"
    static let pinError = "pin_error"
    static let pinAttemptsLeft = "pin_attempts_left"
    static let pinRandom = "pin_random"
    static let pinDescription = "pin_description"

    static func tab(_ name: String) -> String {
        "tab_\(name.lowercased())"
    }

    static let balanceTotal = "balance_total"
    static let balanceConverted = "balance_converted"

    static let balanceScan = "balance_scan"
    static let balanceReceive = "balance_receive"
    static let balanceSend = "balance_send"
    static let balanceSwap = "balance_swap"

    static let balanceTransactions = "balance_transactions"
    static let balanceManageAccounts = "balance_manage_accounts"
    static let balanceManageCoins = "balance_manage_coins"
    static let balanceSyncIndicator = "balance_sync_indicator"
    static let balanceNoInternet = "balance_no_internet"
    /// The copy-address item of a wallet's menu in the balance list; public for chain screens that supply their
    /// own item.
    public static let balanceCopyAddress = "balance_copy_address"

    static func balanceItem(_ coinCode: String) -> String {
        "balance_item_\(coinCode)"
    }

    static func balanceItemAmount(_ coinCode: String) -> String {
        "balance_item_\(coinCode)_amount"
    }

    static func balanceItemSync(_ coinCode: String, _ state: String) -> String {
        "balance_item_\(coinCode)_\(state)"
    }

    static let tokenBalance = "token_balance"
    static let tokenConverted = "token_converted"
    static let tokenChart = "token_chart"
    static let tokenReceive = "token_receive"
    static let tokenSend = "token_send"
    static let tokenSwap = "token_swap"
    static let tokenTronViewAddress = "token_tron_view_address"
    public static let tokenBirthdayHeight = "token_birthday_height"

    static let receiveAddress = "receive_address"
    static let receiveNetwork = "receive_network"
    static let receiveFormat = "receive_format"
    public static let receiveAddressType = "receive_address_type"
    static let receiveSetAmount = "receive_set_amount"
    static let receiveShare = "receive_share"
    static let receiveCopy = "receive_copy"

    static func usedAddressesTab(_ tab: String) -> String {
        "used_addresses_tab_\(tab)"
    }

    static func manageCoin(_ coinCode: String, _ blockchainUid: String) -> String {
        "manage_coin_\(coinCode)_\(blockchainUid)"
    }

    static let manageCoinsAddToken = "manage_coins_add_token"

    static func manageCoinsInfo(_ coinCode: String, _ blockchainUid: String) -> String {
        "manage_coins_info_\(coinCode)_\(blockchainUid)"
    }

    static func manageCoinsTab(_ tab: String) -> String {
        "manage_coins_tab_\(tab)"
    }

    static func walletPickerTab(_ tab: String) -> String {
        "wallet_picker_tab_\(tab)"
    }

    static let sendAmountInput = "send_amount_input"
    static let sendRecipientRow = "send_recipient_row"
    static let sendNext = "send_next"
    static let sendAction = "send_action"
    static let sendBalance = "send_balance"
    static func sendPercent(_ percent: Int) -> String {
        "send_percent_\(percent)"
    }

    static let sendMax = "send_max"
    static let sendClear = "send_clear"
    static let sendFiatInput = "send_fiat_input"
    static let sendCaution = "send_caution"
    static func sendTab(_ tab: String) -> String {
        "send_tab_\(tab)"
    }

    static let sendErrorCopy = "send_error_copy"
    static let sendSettings = "send_settings"
    /// The phishing alert Send and CrossPay show before going on to a flagged recipient. `riskyAddressCancel` names its
    /// `Change Address` button, which took the place of `Cancel`
    static let riskyAddressContinue = "risky_address_continue"
    static let riskyAddressCancel = "risky_address_cancel"

    static let cryptoPayTokenListRetry = "crypto_pay_token_list_retry"

    /// The text an address input shows in place of its field while it is not focused
    static func inputValue(_ input: String) -> String {
        "\(input)_value"
    }

    static let enterAddressInput = "enter_address_input"
    static let enterAddressInputValue = inputValue(enterAddressInput)
    static let enterAddressSubmit = "enter_address_submit"
    static let enterAddressError = "enter_address_error"
    /// The phishing check status inside the Enter Address input
    static let enterAddressCheckStatus = "enter_address_check_status"
    static let enterAddressScan = "enter_address_scan"
    static let enterAddressPaste = "enter_address_paste"
    static let enterAddressClear = "enter_address_clear"
    static func enterAddressTab(_ tab: String) -> String {
        "enter_address_tab_\(tab)"
    }

    static func enterAddressRecent(_ index: Int) -> String {
        "enter_address_recent_\(index)"
    }

    static func enterAddressWallet(_ index: Int) -> String {
        "enter_address_wallet_\(index)"
    }

    static func enterAddressContact(_ index: Int) -> String {
        "enter_address_contact_\(index)"
    }

    static let enterAddressAddContact = "enter_address_add_contact"

    public static let confirmAmount = "confirm_amount"
    public static let confirmRecipient = "confirm_recipient"
    public static let confirmNetworkFee = "confirm_network_fee"
    static let confirmSend = "confirm_send"

    static let feeSettingsMaxFeeInput = "fee_settings_max_fee_input"
    static let feeSettingsMaxFeeMinus = "fee_settings_max_fee_minus"
    static let feeSettingsMaxFeePlus = "fee_settings_max_fee_plus"
    static let feeSettingsTipsInput = "fee_settings_tips_input"
    static let feeSettingsTipsMinus = "fee_settings_tips_minus"
    static let feeSettingsTipsPlus = "fee_settings_tips_plus"
    static let feeSettingsGasPriceInput = "fee_settings_gas_price_input"
    static let feeSettingsGasPriceMinus = "fee_settings_gas_price_minus"
    static let feeSettingsGasPricePlus = "fee_settings_gas_price_plus"
    static let feeSettingsFeeRateInput = "fee_settings_fee_rate_input"
    static let feeSettingsFeeRateMinus = "fee_settings_fee_rate_minus"
    static let feeSettingsFeeRatePlus = "fee_settings_fee_rate_plus"

    static let nonceInput = "nonce_input"
    static let nonceMinus = "nonce_minus"
    static let noncePlus = "nonce_plus"

    static let resendFeeInput = "resend_fee_input"
    static let resendFeeMinus = "resend_fee_minus"
    static let resendFeePlus = "resend_fee_plus"

    static let txEmpty = "tx_empty"
    static let txFilter = "tx_filter"
    static func txItem(_ uid: String) -> String {
        "tx_item_\(uid.prefix(8))"
    }

    static func txInfoStatus(_ state: String) -> String {
        "tx_info_status_\(state)"
    }

    static func txInfoHash(_ hash: String) -> String {
        "tx_info_hash_\(hash.prefix(8))"
    }

    static func activityTab(_ tab: String) -> String {
        "activity_tab_\(tab)"
    }

    static let activityEmpty = "activity_empty"

    static func activityItem(_ uid: String) -> String {
        "activity_item_\(uid.prefix(8))"
    }

    static func marketTab(_ tab: String) -> String {
        "market_tab_\(tab)"
    }

    static let marketSearch = "market_search"
    static let marketSearchFilters = "market_search_filters"
    static let marketSearchFavorite = "market_search_favorite"

    static func marketSearchCoin(_ coinUid: String) -> String {
        "market_search_coin_\(coinUid)"
    }

    static func marketSearchRecent(_ coinUid: String) -> String {
        "market_search_recent_\(coinUid)"
    }

    static func marketSearchPopular(_ coinUid: String) -> String {
        "market_search_popular_\(coinUid)"
    }

    static let marketFavoritesEdit = "market_favorites_edit"

    static let swapInfoMore = "swap_info_more"
    static let swapInfoCopyRawData = "swap_info_copy_raw_data"

    static let swapTokenIn = "swap_token_in"
    static let swapTokenOut = "swap_token_out"
    static let swapAmountIn = "swap_amount_in"
    static let swapAmountOut = "swap_amount_out"
    static let swapSwitch = "swap_switch"
    static let swapNext = "swap_next"
    static let swapError = "swap_error"
    static let swapProvider = "swap_provider"
    static let swapBalance = "swap_balance"
    static func swapPercent(_ percent: Int) -> String {
        "swap_percent_\(percent)"
    }

    static let swapMax = "swap_max"
    static let swapClear = "swap_clear"
    static let swapFiatIn = "swap_fiat_in"
    static let swapFiatOut = "swap_fiat_out"
    static let swapRoute = "swap_route"
    static let swapPrice = "swap_price"
    static let swapSuggestedPath = "swap_suggested_path"
    static let swapCaution = "swap_caution"
    static let swapTabStandard = "swap_tab_standard"
    static let swapTabSplit = "swap_tab_split"
    static let swapTabCrossPay = "swap_tab_crosspay"
    static let swapRecipient = "swap_recipient"
    static let swapPayToken = "swap_pay_token"
    /// The CrossPay tab's form, whose tap closes the keyboard
    static let swapCrossPayForm = "swap_crosspay_form"
    static let slippageInput = "slippage_input"
    static let slippageMinus = "slippage_minus"
    static let slippagePlus = "slippage_plus"
    static func swapCoin(_ coinCode: String, _ blockchainUid: String) -> String {
        "swap_coin_\(coinCode)_\(blockchainUid)"
    }

    static let settingsManageWallets = "settings_manage_wallets"
    static let settingsBlockchain = "settings_blockchain"
    static let settingsSecurity = "settings_security"
    static let settingsPrivacy = "settings_privacy"
    static let privacyShareUiData = "privacy_share_ui_data"
    static let settingsContacts = "settings_contacts"
    static let settingsAppSettings = "settings_app_settings"
    static let settingsBackupManager = "settings_backup_manager"
    static let settingsAbout = "settings_about"
    static let settingsDappConnection = "settings_dapp_connection"

    static func dappConnectionDisconnect(_ host: String) -> String {
        "dapp_connection_disconnect_\(host)"
    }

    static let wcRequestFeeInfo = "wc_request_fee_info"
    static let settingsSubscription = "settings_subscription"
    static let settingsPrioritySupport = "settings_priority_support"
    static let settingsRateUs = "settings_rate_us"
    static let settingsTellFriends = "settings_tell_friends"
    static let settingsFaq = "settings_faq"
    static let settingsTelegram = "settings_telegram"
    static let settingsTwitter = "settings_twitter"
    static let settingsDebugSimulateFailSwap = "settings_debug_simulate_fail_swap"
    static let settingsDebugBrandColor = "settings_debug_brand_color"
    static let settingsDebugTestNet = "settings_debug_test_net"
    static let settingsDebugEmulatePurchase = "settings_debug_emulate_purchase"

    static func faqTab(_ index: Int) -> String {
        "faq_tab_\(index)"
    }

    static let premiumClose = "premium_close"
    /// The button under the feature list; it opens the list of plans
    static let premiumSubscribe = "premium_subscribe"

    static func premiumPlan(_ id: String) -> String {
        "premium_plan_\(id)"
    }

    static let premiumPlansPromoCode = "premium_plans_promo_code"
    /// One text holding both links, Terms and Privacy
    static let premiumPlansAgreement = "premium_plans_agreement"
    static let premiumPlansSubscribe = "premium_plans_subscribe"
    /// The page shown after a purchase
    static let premiumSubscribedClose = "premium_subscribed_close"
    static let premiumSubscribedGoToApp = "premium_subscribed_go_to_app"

    static let appearanceBaseCurrency = "appearance_base_currency"
    static let appearanceReset = "appearance_reset"
    static let appearanceTheme = "appearance_theme"
    static let appearancePriceChange = "appearance_price_change"
    static let appearanceLaunchScreen = "appearance_launch_screen"
    static let appearanceBalanceValue = "appearance_balance_value"
    static let appearanceShowRecentAddresses = "appearance_show_recent_addresses"
    static let appearanceLanguage = "appearance_language"
    static func currency(_ code: String) -> String {
        "currency_\(code)"
    }

    static let aboutAppStatus = "about_app_status"
    static let aboutTerms = "about_terms"

    static let securityPasscode = "security_passcode"
    static let securityBiometrics = "security_biometrics"
    static let securityAutolock = "security_autolock"
    static func autolockInterval(_ raw: String) -> String {
        "autolock_\(raw)"
    }

    /// The Phishing Check toggle, which took the place of the Secure Send toggle: the name is kept for existing UI tests
    static let securitySecureSend = "security_secure_send"
    static let securityBalanceAutoHide = "security_balance_auto_hide"
    static let securityScamProtection = "security_scam_protection"
    static let securitySwapProtection = "security_swap_protection"
    static let securityRobberyProtectionAdd = "security_robbery_protection_add"
    static let securityRobberyProtectionEdit = "security_robbery_protection_edit"
    static let securityRobberyProtectionDisable = "security_robbery_protection_disable"
    static let robberyProtectionDisableConfirm = "robbery_protection_disable_confirm"

    static func accountRow(_ index: Int) -> String {
        "account_row_\(index)"
    }

    static func accountOptions(_ index: Int) -> String {
        "account_options_\(index)"
    }

    static let accountAdd = "account_add"
    static let accountAddNewWallet = "account_add_new_wallet"
    static let accountAddExistingWallet = "account_add_existing_wallet"

    static let accountManualBackup = "account_manual_backup"
    static let accountUnlink = "account_unlink"
    static let accountNameInput = "account_name_input"
    static let accountNameClear = "account_name_clear"
    static let accountSave = "account_save"
    static func unlinkConfirm(_ index: Int) -> String {
        "unlink_confirm_\(index)"
    }

    static let unlinkDelete = "unlink_delete"

    static let birthdayInput = "birthday_input"
    static let birthdayDate = "birthday_date"
    static let birthdayPaste = "birthday_paste"
    static let birthdayClear = "birthday_clear"

    static func indicatorSettingInput(_ field: String) -> String {
        "indicator_setting_input_\(field)"
    }

    static let contactNameInput = "contact_name_input"
    static let contactAddressInput = "contact_address_input"
    static let contactAddressScan = "contact_address_scan"
    static let contactAddressPaste = "contact_address_paste"
    static let contactAddressClear = "contact_address_clear"
    static let contactAddressBlockchainValue = "contact_address_blockchain_value"

    static let contactsAdd = "contacts_add"
    static let contactsAddEmpty = "contacts_add_empty"
    static let contactsSettings = "contacts_settings"

    static let evmSourceUrlInput = "evm_source_url_input"
    static let evmSourceUrlScan = "evm_source_url_scan"
    static let evmSourceUrlPaste = "evm_source_url_paste"
    static let evmSourceUrlClear = "evm_source_url_clear"
    static let evmSourceAuthInput = "evm_source_auth_input"
    static let evmSourceAuthPaste = "evm_source_auth_paste"
    static let evmSourceAuthClear = "evm_source_auth_clear"
    static let evmSourceAuthEye = "evm_source_auth_eye"

    static let evmNetworkAutoSelect = "evm_network_auto_select"
    static let evmNetworkAddNew = "evm_network_add_new"
    static let evmNetworkSave = "evm_network_save"
    static let evmNetworkClose = "evm_network_close"

    static func evmNetworkSource(_ url: String) -> String {
        "evm_network_source_\(url)"
    }

    static let addTokenInput = "add_token_input"
    static let addTokenScan = "add_token_scan"
    static let addTokenPaste = "add_token_paste"
    static let addTokenClear = "add_token_clear"

    static let showExtendedKeyPurpose = "show_extended_key_purpose"
    static let showExtendedKeyBlockchain = "show_extended_key_blockchain"
    static let showExtendedKeyAccount = "show_extended_key_account"
}
