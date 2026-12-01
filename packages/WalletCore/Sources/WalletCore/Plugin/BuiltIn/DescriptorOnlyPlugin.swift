import Foundation

/// A built-in family that so far contributes only its descriptors. It conforms to no capability, so every
/// behaviour of its chains stays on the legacy code paths until the family's real plugin replaces it.
final class DescriptorOnlyPlugin: BlockchainPlugin {
    let id: String
    let descriptors: [BlockchainDescriptor]

    init(id: String, descriptors: [BlockchainDescriptor]) {
        self.id = id
        self.descriptors = descriptors
    }

    func bootstrap(context _: PluginContext) throws {}
}
