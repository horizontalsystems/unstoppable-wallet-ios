/// The plugins still inside `WalletCore`, which the legacy `Core.initApp(config:widgetRefresher:)` registers.
/// NEAR, XRP, Solana, Stellar, TON, Zano, Monero, THORChain and Zcash live in their own packages and are listed by the
/// app. Each family is a descriptor-only plugin for now; its id is the one the family's real plugin takes over.
public enum BuiltInPlugins {
    public static func all() -> [BlockchainPlugin] {
        BuiltInDescriptors.families.map { DescriptorOnlyPlugin(id: $0.id, descriptors: $0.descriptors) }
    }
}
