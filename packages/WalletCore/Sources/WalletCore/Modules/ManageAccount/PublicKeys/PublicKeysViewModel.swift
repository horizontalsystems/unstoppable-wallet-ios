struct PublicKeysViewModel {
    let account: Account
    let showEvmAddress: Bool
    let showTronAddress: Bool
    let showAccountExtendedPublicKey: Bool
    /// The plugins' `.standard` rows, shown after the account extended public key row
    let pluginItems: [KeyScreenItem]
    /// The plugins' `.end` rows, shown after the `.standard` ones
    let endPluginItems: [KeyScreenItem]
    /// The plugins' `.last` rows, shown after every other row
    let lastPluginItems: [KeyScreenItem]
    let showZcashViewingKey: Bool

    init(account: Account) {
        self.account = account

        switch account.type {
        case .mnemonic, .passkeyOwned, .evmPrivateKey, .evmAddress: showEvmAddress = true
        default: showEvmAddress = false
        }

        // mirrors the AccountAddress Tron providers (AccountAddressProvider.tronAddress); must stay in sync
        switch account.type {
        case .mnemonic, .trcPrivateKey, .tronAddress: showTronAddress = true
        default: showTronAddress = false
        }

        switch account.type {
        case .mnemonic, .hdExtendedKey: showAccountExtendedPublicKey = true
        default: showAccountExtendedPublicKey = false
        }

        let allPluginItems = Core.shared.registry.accountCapabilities.flatMap { $0.publicKeyItems(account: account) }
        pluginItems = allPluginItems.filter { $0.placement == .standard }
        endPluginItems = allPluginItems.filter { $0.placement == .end }
        lastPluginItems = allPluginItems.filter { $0.placement == .last }

        switch account.type {
        case .mnemonic, .zcashViewingKey: showZcashViewingKey = true
        default: showZcashViewingKey = false
        }
    }

    var accountType: AccountType {
        account.type
    }
}
