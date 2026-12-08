/// Zcash.
public final class ZcashPlugin: BlockchainPlugin {
    public let id = "zcash"
    public let descriptors = BuiltInDescriptors.zcash

    public init() {}

    public func bootstrap(context _: PluginContext) throws {}
}
