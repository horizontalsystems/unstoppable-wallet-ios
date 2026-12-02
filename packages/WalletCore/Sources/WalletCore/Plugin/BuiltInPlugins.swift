/// The plugins still inside `WalletCore`, which the legacy `Core.initApp(config:widgetRefresher:)` registers.
/// NEAR lives in `packages/WalletNear` and is listed by the app. A family with a real plugin returns it; the rest
/// are descriptor-only plugins for now, whose id the family's real plugin takes over.
public enum BuiltInPlugins {
    public static func all() -> [BlockchainPlugin] {
        BuiltInDescriptors.families.map { family in
            switch family.id {
            case "xrp": return XrpPlugin()
            default: return DescriptorOnlyPlugin(id: family.id, descriptors: family.descriptors)
            }
        }
    }
}
