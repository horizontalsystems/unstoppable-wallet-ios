import Foundation
import MarketKit

public protocol ISwapExecutable {}

public protocol IPrepared {}

public struct DirectPrepared: IPrepared {
    public let executable: ISwapExecutable

    public init(executable: ISwapExecutable) {
        self.executable = executable
    }
}

public struct BroadcastResult {
    public let txHash: String?
    public let trackingHandle: String?

    public init(txHash: String?, trackingHandle: String?) {
        self.txHash = txHash
        self.trackingHandle = trackingHandle
    }
}

public protocol ISwapBroadcaster {
    // how often the confirm screen may re-run prepare; nil = handler default
    var expirationDuration: Int? { get }
    func prepare(_ executable: ISwapExecutable) async throws -> IPrepared
    func submit(_ prepared: IPrepared) async throws -> BroadcastResult
}

public extension ISwapBroadcaster {
    var expirationDuration: Int? {
        nil
    }
}

public protocol ISwapBroadcasterType {
    static func make(blockchainType: BlockchainType, account: Account) -> ISwapBroadcaster?
}

// extensible: downstream apps add errors via `extension SwapBroadcasterError { static var ... }`
public struct SwapBroadcasterError: Error, Equatable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static var noBroadcaster: Self {
        .init(rawValue: "noBroadcaster")
    }

    public static var dataMismatch: Self {
        .init(rawValue: "dataMismatch")
    }
}
