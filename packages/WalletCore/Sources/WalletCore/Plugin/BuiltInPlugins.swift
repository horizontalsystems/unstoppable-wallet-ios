/// The plugins still inside `WalletCore`, which the legacy `Core.initApp(config:widgetRefresher:)` registers.
/// NEAR lives in `packages/WalletNear` and is listed by the app.
public enum BuiltInPlugins {
    public static func all() -> [BlockchainPlugin] {
        []
    }
}
