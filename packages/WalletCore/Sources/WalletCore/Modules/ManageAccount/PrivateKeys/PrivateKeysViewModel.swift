import Foundation

struct PrivateKeysViewModel {
    let account: Account
    let showEvmPrivateKey: Bool
    let showTronPrivateKey: Bool
    /// The plugins' `.standard` rows, shown after the Tron row
    let pluginItems: [KeyScreenItem]
    /// The plugins' `.end` rows, shown after the `.standard` ones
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

        let allPluginItems = Core.shared.registry.privateKeyItems(account: account)
        pluginItems = allPluginItems.filter { $0.placement == .standard }
        endPluginItems = allPluginItems.filter { $0.placement == .end }
        lastPluginItems = allPluginItems.filter { $0.placement == .last }
    }

    var accountType: AccountType {
        account.type
    }
}
