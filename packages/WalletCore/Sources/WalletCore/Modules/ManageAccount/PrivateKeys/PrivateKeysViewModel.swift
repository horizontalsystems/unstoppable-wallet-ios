struct PrivateKeysViewModel {
    let account: Account
    let showEvmPrivateKey: Bool
    let showTronPrivateKey: Bool
    /// The plugins' `.standard` rows, shown after the Tron row
    let pluginItems: [KeyScreenItem]
    let showBip32RootKey: Bool
    let showAccountExtendedPrivateKey: Bool
    /// The plugins' `.end` rows, shown last
    let endPluginItems: [KeyScreenItem]
    /// The plugins' `.last` rows, shown after the `.end` ones
    let lastPluginItems: [KeyScreenItem]

    init(account: Account) {
        self.account = account

        switch account.type {
        case .mnemonic, .evmPrivateKey: showEvmPrivateKey = true
        default: showEvmPrivateKey = false
        }

        switch account.type {
        case .mnemonic, .trcPrivateKey: showTronPrivateKey = true
        default: showTronPrivateKey = false
        }

        let allPluginItems = Core.shared.registry.accountCapabilities.flatMap { $0.privateKeyItems(account: account) }
        pluginItems = allPluginItems.filter { $0.placement == .standard }
        endPluginItems = allPluginItems.filter { $0.placement == .end }
        lastPluginItems = allPluginItems.filter { $0.placement == .last }

        showBip32RootKey = Self.showBip32RootKey(accountType: account.type)
        showAccountExtendedPrivateKey = Self.showAccountExtendedPrivateKey(accountType: account.type)
    }

    var accountType: AccountType {
        account.type
    }

    private static func showBip32RootKey(accountType: AccountType) -> Bool {
        switch accountType {
        case .mnemonic: return true
        case let .hdExtendedKey(key):
            switch key {
            case .private:
                switch key.derivedType {
                case .master: return true
                default: return false
                }
            default: return false
            }
        default: return false
        }
    }

    private static func showAccountExtendedPrivateKey(accountType: AccountType) -> Bool {
        switch accountType {
        case .mnemonic: return true
        case let .hdExtendedKey(key):
            switch key {
            case .private: return true
            default: return false
            }
        default: return false
        }
    }
}
