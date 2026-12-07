/// A block of the App Status screen's "Blockchains" section: a title and the kit's status, as nested key-value pairs.
public struct StatusBlock {
    public let title: String
    public let statusInfo: [(String, Any)]

    public init(title: String, statusInfo: [(String, Any)]) {
        self.title = title
        self.statusInfo = statusInfo
    }
}

/// App lifecycle hooks of the plugin's kits.
///
/// - `didEnterBackground()` and `willEnterForeground()` are called on the thread `AppManager` is called on (main).
/// - `clear(exceptAccountIds:)` is called on a background queue from `KitCleaner`.
/// - `statusBlocks()` is called on a background task when the App Status screen opens.
/// - `didFinishLaunching()` is called on the main thread from `AppManager.didFinishLaunching()`, after the wallets are
///   preloaded and kit cleaning is started; `KitCleaner` runs the cleaning on a background queue, so it may still be
///   running, and the plugin's `clear(exceptAccountIds:)` may not have been called yet.
public protocol LifecycleCapability: BlockchainPlugin {
    func didEnterBackground()
    func willEnterForeground()
    func clear(exceptAccountIds: [String]) throws
    /// The plugin's blocks of the App Status screen, shown after those of the wallets and the EVM kits; a wallet
    /// whose descriptor has `.appStatusVisible` already gets its adapter's block.
    func statusBlocks() -> [StatusBlock]
    /// Launch work of the plugin's kits, such as resolving a node before the adapters are created. It must not block.
    func didFinishLaunching()
}

public extension LifecycleCapability {
    func statusBlocks() -> [StatusBlock] {
        []
    }

    func didFinishLaunching() {}
}
