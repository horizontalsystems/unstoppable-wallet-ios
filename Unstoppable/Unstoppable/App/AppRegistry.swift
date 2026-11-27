import Foundation
import WalletCore
import WalletNear

/// The one file of the app that names blockchain plugins and gives each its chain-specific configuration.
enum AppRegistry {
    static func plugins() -> [BlockchainPlugin] {
        BuiltInPlugins.all() + [NearPlugin(fastNearApiKey: infoPlistString(key: "FastNearApiKey"))]
    }

    static func initCore(widgetRefresher: IWidgetRefresher) throws {
        try Core.initApp(config: Core.Config(), plugins: plugins(), widgetRefresher: widgetRefresher)
    }

    /// A non-empty string value of the app's Info.plist, or nil.
    private static func infoPlistString(key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}
