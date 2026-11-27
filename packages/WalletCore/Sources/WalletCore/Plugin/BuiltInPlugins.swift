/// The plugins the legacy `Core.initApp(config:widgetRefresher:)` registers.
public enum BuiltInPlugins {
    public static func all() -> [BlockchainPlugin] {
        [NearPlugin(fastNearApiKey: AppConfig.fastNearApiKey)]
    }
}
