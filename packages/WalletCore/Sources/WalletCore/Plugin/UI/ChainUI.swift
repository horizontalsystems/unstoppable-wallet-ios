import Foundation

/// The screens a host supplies for one plugin's blockchains, registered next to the plugin with `Core.initApp`.
/// A chain package holds no view: its screens live in the host, which pairs each with the plugin through `pluginId`.
/// The provider kinds (`ReceiveUI`, `TokenPageUI`, …) refine this protocol; the generic screens ask a provider first,
/// then the plugin's legacy capability requirement, then the built-in fallback.
///
/// `pluginId` and `RestoreSettingsUI.restoreSettingsHandlers` are constants, read during `Core.init`; `start()` and
/// every view- or item-building member are called on the main thread. A provider is created before `Core` exists and
/// possibly off the main actor (in tests): its `init` must not touch main-only state or `Core.shared`; do that in
/// `start()`.
public protocol ChainUI: AnyObject {
    /// The `BlockchainPlugin.id` of the plugin this UI belongs to. A provider whose id names no registered plugin is
    /// dropped.
    var pluginId: String { get }
    /// Called once, after `Core.instance` is set and the handler lists are installed: subscribe to the plugin's events here.
    func start()
}

public extension ChainUI {
    func start() {}
}
