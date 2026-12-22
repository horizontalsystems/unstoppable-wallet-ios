import Foundation
import MarketKit
import RxRelay
import RxSwift
import ThorChainKit
import WalletCore

final class ThorChainEndpointManager {
    static let endpointFamilyKey = "thorchain-endpoint-family"
    static let autoSelectKey = "thorchain-auto-select"
    /// The probe timeout in Auto-Select mode, so a black-holed family cannot hold every cold lease for the whole request
    /// timeout. Matches the kit's first-attempt read timeout.
    static let autoSelectProbeTimeout: TimeInterval = 8

    private let blockchainSettingsStorage: BlockchainSettingsStorage?
    private let endpointProvider: IThorChainEndpointConfigurationProvider
    private let blockchainType: BlockchainType
    private let endpointRelay = PublishRelay<Void>()
    // Stand-ins for the storage when there is none. Never touched when storage is present, so the production path, read
    // on `ThorChainKitManager`'s queue, does not share these unsynchronized fields with the main thread.
    private var transientEndpointFamilyId: String?
    private var transientAutoSelectEnabled: Bool?

    init(blockchainSettingsStorage: BlockchainSettingsStorage, endpointProvider: IThorChainEndpointConfigurationProvider, blockchainType: BlockchainType = .thorChain) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.endpointProvider = endpointProvider
        self.blockchainType = blockchainType
    }

    convenience init(endpointProvider: IThorChainEndpointConfigurationProvider, blockchainType: BlockchainType = .thorChain) {
        self.init(blockchainSettingsStorage: nil, endpointProvider: endpointProvider, blockchainType: blockchainType)
    }

    private init(blockchainSettingsStorage: BlockchainSettingsStorage?, endpointProvider: IThorChainEndpointConfigurationProvider, blockchainType: BlockchainType) {
        self.blockchainSettingsStorage = blockchainSettingsStorage
        self.endpointProvider = endpointProvider
        self.blockchainType = blockchainType
    }

    var endpointObservable: Observable<Void> {
        endpointRelay.asObservable()
    }

    func endpointFamilies() throws -> [ThorChainKit.EndpointFamilyDescriptor] {
        try endpointProvider.configuration().value.families
    }

    func endpointFamily() throws -> ThorChainKit.EndpointFamilyDescriptor {
        try endpointFamily(configuration: endpointProvider.configuration())
    }

    private func endpointFamily(configuration: ThorChainEndpointConfiguration) throws -> ThorChainKit.EndpointFamilyDescriptor {
        let endpointFamilies = configuration.value.families

        if let savedId = storedEndpointFamilyId,
           let endpointFamily = endpointFamilies.first(where: { $0.id == savedId })
        {
            return endpointFamily
        }

        guard let endpointFamily = endpointFamilies.first else {
            throw ThorChainEndpointManagerError.noEndpointFamilies
        }
        return endpointFamily
    }

    // MARK: Auto-Select

    /// Auto-Select needs more than one family to move between.
    var autoSelectSupported: Bool {
        ((try? endpointFamilies()) ?? []).count > 1
    }

    /// An explicitly saved flag wins. Without one, Auto-Select is on while the network is on its first family, so a user
    /// who deliberately picked another family keeps it. Same rule as `EvmSyncSourceManager.autoSelectEnabled`.
    var autoSelectEnabled: Bool {
        guard let configuration = try? endpointProvider.configuration() else {
            return false
        }

        return autoSelectEnabled(configuration: configuration)
    }

    private func autoSelectEnabled(configuration: ThorChainEndpointConfiguration) -> Bool {
        let endpointFamilies = configuration.value.families
        guard endpointFamilies.count > 1 else {
            return false
        }

        if let value = storedAutoSelectEnabled {
            return value
        }

        return (try? endpointFamily(configuration: configuration).id) == endpointFamilies.first?.id
    }

    /// The stored flag; a value other than "true" or "false" reads as none.
    private var storedAutoSelectEnabled: Bool? {
        guard let blockchainSettingsStorage else {
            return transientAutoSelectEnabled
        }

        switch blockchainSettingsStorage.value(blockchainType: blockchainType, key: Self.autoSelectKey) {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    private var storedEndpointFamilyId: String? {
        guard let blockchainSettingsStorage else {
            return transientEndpointFamilyId
        }

        return blockchainSettingsStorage.value(blockchainType: blockchainType, key: Self.endpointFamilyKey)
    }

    private func saveAutoSelect(enabled: Bool) {
        guard let blockchainSettingsStorage else {
            transientAutoSelectEnabled = enabled
            return
        }

        blockchainSettingsStorage.save(value: enabled ? "true" : "false", blockchainType: blockchainType, key: Self.autoSelectKey)
    }

    private func saveEndpointFamilyId(_ familyId: String) {
        guard let blockchainSettingsStorage else {
            transientEndpointFamilyId = familyId
            return
        }

        blockchainSettingsStorage.save(value: familyId, blockchainType: blockchainType, key: Self.endpointFamilyKey)
    }

    /// Every family with cross-family failover in Auto-Select mode, else the selected family alone.
    func endpointConfiguration() throws -> ThorChainEndpointConfiguration {
        let configuration = try endpointProvider.configuration()

        let value: ThorChainKit.EndpointConfiguration
        if autoSelectEnabled(configuration: configuration) {
            value = try ThorChainKit.EndpointConfiguration(
                families: configuration.value.families,
                midgardURLs: configuration.value.midgardURLs,
                policy: ThorChainKit.EndpointPolicy(crossFamilyFailover: true, probeTimeout: Self.autoSelectProbeTimeout)
            )
        } else {
            value = try ThorChainKit.EndpointConfiguration(
                families: [endpointFamily(configuration: configuration)],
                midgardURLs: configuration.value.midgardURLs
            )
        }

        return ThorChainEndpointConfiguration(value: value, approvedMainnetHosts: configuration.approvedMainnetHosts)
    }

    /// Saves the mode and the family together and notifies once. The flag is saved as false where Auto-Select is not
    /// supported.
    func saveSelection(autoSelectEnabled: Bool, endpointFamily: ThorChainKit.EndpointFamilyDescriptor) throws {
        let endpointFamilies = try endpointFamilies()
        guard endpointFamilies.contains(endpointFamily) else {
            throw ThorChainEndpointManagerError.unknownEndpointFamily
        }

        saveAutoSelect(enabled: autoSelectEnabled && endpointFamilies.count > 1)
        saveEndpointFamilyId(endpointFamily.id)
        endpointRelay.accept(())
    }

    var backup: EndpointBackup {
        .init(familyId: try? endpointFamily().id, autoSelect: autoSelectSupported ? autoSelectEnabled : nil)
    }

    func setCurrent(endpointFamily: ThorChainKit.EndpointFamilyDescriptor) throws {
        guard try endpointFamilies().contains(endpointFamily) else {
            throw ThorChainEndpointManagerError.unknownEndpointFamily
        }

        saveEndpointFamilyId(endpointFamily.id)
        endpointRelay.accept(())
    }

    /// Restores the family and, when the backup has it, the Auto-Select flag; notifies once. A backup without the flag
    /// (an older one, or Android's) leaves the device's flag as it is.
    func restore(backup: EndpointBackup) {
        let endpointFamilies = (try? endpointFamilies()) ?? []
        var changed = false

        if let familyId = backup.familyId, let endpointFamily = endpointFamilies.first(where: { $0.id == familyId }) {
            saveEndpointFamilyId(endpointFamily.id)
            changed = true
        }

        if let autoSelect = backup.autoSelect, endpointFamilies.count > 1 {
            saveAutoSelect(enabled: autoSelect)
            changed = true
        }

        if changed {
            endpointRelay.accept(())
        }
    }
}

enum ThorChainEndpointManagerError: Error {
    case noEndpointFamilies
    case unknownEndpointFamily
}

extension ThorChainEndpointManager {
    /// Android's cross-platform schema — {blockchain_type_id, name} — plus the optional `auto_select` flag. Endpoint
    /// family ids match Android's source names ("Keplr", "Rorcual", …), so the name is the id itself and the selected
    /// node survives a cross-platform restore.
    struct EndpointBackup: Codable {
        let familyId: String?
        let autoSelect: Bool?

        init(familyId: String?, autoSelect: Bool? = nil) {
            self.familyId = familyId
            self.autoSelect = autoSelect
        }

        /// A malformed `auto_select` is dropped instead of failing the whole section.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            familyId = try container.decodeIfPresent(String.self, forKey: .name)
            autoSelect = try? container.decodeIfPresent(Bool.self, forKey: .autoSelect)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(familyId == "Mayanode" ? BlockchainType.mayaChain.uid : BlockchainType.thorChain.uid, forKey: .blockchainTypeId)
            try container.encodeIfPresent(familyId, forKey: .name)
            try container.encodeIfPresent(autoSelect, forKey: .autoSelect)
        }

        enum CodingKeys: String, CodingKey {
            case blockchainTypeId = "blockchain_type_id"
            case name
            case autoSelect = "auto_select"
        }
    }
}
