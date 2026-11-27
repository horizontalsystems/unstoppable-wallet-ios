import WalletCore

/// The one file of the app that names blockchain plugins.
enum AppRegistry {
    static func plugins() -> [BlockchainPlugin] {
        BuiltInPlugins.all()
    }

    static func initCore(widgetRefresher: IWidgetRefresher) throws {
        try Core.initApp(config: Core.Config(), plugins: plugins(), widgetRefresher: widgetRefresher)
    }
}
