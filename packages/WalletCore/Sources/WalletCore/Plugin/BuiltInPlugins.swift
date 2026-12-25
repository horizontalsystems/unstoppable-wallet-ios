/// The plugins still inside `WalletCore`, which the legacy `Core.initApp(config:widgetRefresher:)` registers.
/// NEAR, XRP, Solana, Stellar, TON, Zano, Monero, THORChain and Zcash live in their own packages and are listed by the
/// app. The Bitcoin family has its plugin; the others are descriptor-only for now, under the id their real plugin takes over.
public enum BuiltInPlugins {
    public static func all() -> [BlockchainPlugin] {
        [BitcoinPlugin()] + BuiltInDescriptors.families.map { DescriptorOnlyPlugin(id: $0.id, descriptors: $0.descriptors) }
    }
}
