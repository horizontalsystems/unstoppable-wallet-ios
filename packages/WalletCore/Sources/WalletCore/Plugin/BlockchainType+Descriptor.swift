import MarketKit

extension BlockchainType {
    /// The registered plugin's facts about this blockchain; nil for a chain no plugin describes. Before
    /// `Core.instance` is set (inside `Core.init`) it answers from the built-in table, so a chain of an
    /// external plugin has none there. Reads immutable data: safe on any thread.
    var descriptor: BlockchainDescriptor? {
        if let core = Core.instance {
            return core.registry.descriptor(for: self)
        }

        return BuiltInDescriptors.byType[self]
    }
}
