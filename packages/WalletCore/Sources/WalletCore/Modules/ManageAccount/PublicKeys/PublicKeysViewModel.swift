import Foundation

struct PublicKeysViewModel {
    let account: Account
    let showEvmAddress: Bool
    let showTronAddress: Bool
    /// The plugins' `.standard` rows, shown after the Tron row
    let pluginItems: [KeyScreenItem]
    /// The plugins' `.end` rows, shown after the `.standard` ones
    let endPluginItems: [KeyScreenItem]
    /// The plugins' `.last` rows, shown after every other row
    let lastPluginItems: [KeyScreenItem]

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

        let allPluginItems = Core.shared.registry.publicKeyItems(account: account)
        pluginItems = allPluginItems.filter { $0.placement == .standard }
        endPluginItems = allPluginItems.filter { $0.placement == .end }
        lastPluginItems = allPluginItems.filter { $0.placement == .last }
    }
}
