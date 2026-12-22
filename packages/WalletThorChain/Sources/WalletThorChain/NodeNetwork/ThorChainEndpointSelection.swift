import Combine
import Foundation
import MarketKit
import RxSwift
import ThorChainKit

/// An endpoint family a THORChain or Maya network can be served by: its id (the name the settings show) and the hosts
/// of its two APIs.
public struct ThorChainEndpointFamilyInfo: Hashable, Sendable {
    public let id: String
    public let cosmosRestHost: String
    public let cometBftHost: String
}

/// The endpoint family selection of one network (THORChain or Maya), for the host's endpoint screen. Meant for the main
/// thread: it is not `Sendable`, and `changedPublisher` emits on the thread that made the change, so subscribers hop to main.
public final class ThorChainEndpointSelection {
    public let blockchainType: BlockchainType
    private let endpointManager: ThorChainEndpointManager

    init(blockchainType: BlockchainType, endpointManager: ThorChainEndpointManager) {
        self.blockchainType = blockchainType
        self.endpointManager = endpointManager
    }

    /// The families the network offers; empty when they cannot be read.
    public func families() -> [ThorChainEndpointFamilyInfo] {
        ((try? endpointManager.endpointFamilies()) ?? []).map(Self.info)
    }

    /// The id of the saved family, or of the first one when none is saved; nil when the families cannot be read. It is
    /// the family in use only with Auto-Select off: with it on the network may be served by any of its families.
    public func currentFamilyId() -> String? {
        try? endpointManager.endpointFamily().id
    }

    /// Makes the family with the id current and turns Auto-Select off; throws when the network does not offer it.
    public func select(familyId: String) throws {
        guard let endpointFamily = try endpointManager.endpointFamilies().first(where: { $0.id == familyId }) else {
            throw ThorChainEndpointManagerError.unknownEndpointFamily
        }

        try endpointManager.setCurrent(endpointFamily: endpointFamily)
    }

    /// More than one family, so the network can move between them on its own.
    public var autoSelectSupported: Bool {
        endpointManager.autoSelectSupported
    }

    /// Whether the network moves to another family on its own when the one in use is unavailable; false for a network
    /// with a single family.
    public func autoSelectEnabled() -> Bool {
        endpointManager.autoSelectEnabled
    }

    /// Saves the Auto-Select mode and the family together; throws when the network does not offer the family.
    public func save(autoSelectEnabled: Bool, familyId: String) throws {
        guard let endpointFamily = try endpointManager.endpointFamilies().first(where: { $0.id == familyId }) else {
            throw ThorChainEndpointManagerError.unknownEndpointFamily
        }

        try endpointManager.saveSelection(autoSelectEnabled: autoSelectEnabled, endpointFamily: endpointFamily)
    }

    /// Emits after a new family is made current or the Auto-Select mode changes, on the thread that made the change.
    public var changedPublisher: AnyPublisher<Void, Never> {
        let endpointObservable = endpointManager.endpointObservable

        return Deferred {
            let subject = PassthroughSubject<Void, Never>()
            let disposable = endpointObservable.subscribe(onNext: { subject.send() })

            return subject.handleEvents(receiveCancel: { disposable.dispose() })
        }
        .eraseToAnyPublisher()
    }

    /// More than one family; false when the families cannot be read.
    public var hasChoice: Bool {
        families().count > 1
    }

    private static func info(endpointFamily: ThorChainKit.EndpointFamilyDescriptor) -> ThorChainEndpointFamilyInfo {
        ThorChainEndpointFamilyInfo(
            id: endpointFamily.id,
            cosmosRestHost: endpointFamily.cosmosRestURL.host ?? "",
            cometBftHost: endpointFamily.cometBftURL.host ?? ""
        )
    }
}

public extension ThorChainPlugin {
    /// The endpoint selection of THORChain (`.thorChain`) or of Maya (`.mayaChain`). Requires a bootstrapped plugin;
    /// any other blockchain type is a programming error and stops the app.
    func endpointSelection(blockchainType: BlockchainType) -> ThorChainEndpointSelection {
        precondition(blockchainType == .thorChain || blockchainType == .mayaChain, "Not a THORChain or Maya blockchain type")

        return ThorChainEndpointSelection(blockchainType: blockchainType, endpointManager: endpointManager(blockchainType: blockchainType))
    }
}
