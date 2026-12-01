import Foundation
import WalletCore
import WalletNear

/// The one file of the app that names blockchain plugins and gives each its chain-specific configuration.
enum AppRegistry {
    static func plugins() -> [BlockchainPlugin] {
        var plugins = BuiltInPlugins.all()
        let near = NearPlugin(fastNearApiKey: infoPlistString(key: "FastNearApiKey"))

        // NEAR sits between XRP and Solana in the supported order, as it did before it was a plugin
        if let solanaIndex = plugins.firstIndex(where: { $0.id == "solana" }) {
            plugins.insert(near, at: solanaIndex)
        } else {
            plugins.append(near)
        }

        return plugins
    }

    static func initCore(widgetRefresher: IWidgetRefresher) throws {
        try Core.initApp(config: Core.Config(), plugins: plugins(), widgetRefresher: widgetRefresher)
    }

    /// A non-empty string value of the app's Info.plist, or nil.
    private static func infoPlistString(key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}
