import Foundation
import MarketKit

public enum OpenCryptoPayProof {
    case hex(String) // Type A — OCP server broadcasts.
    case tx(String) // Type B — we already broadcasted.
}

public struct OpenCryptoPayBroadcastResult {
    public let proof: OpenCryptoPayProof
    public let transactionHash: String?

    public init(proof: OpenCryptoPayProof, transactionHash: String?) {
        self.proof = proof
        self.transactionHash = transactionHash
    }
}

/// Type A signs locally without broadcasting; Type B broadcasts and returns hash.
public protocol IOpenCryptoPayBroadcaster {
    func broadcast(data: ISendData) async throws -> OpenCryptoPayBroadcastResult
}

public enum OpenCryptoPayBroadcastError: Error {
    case dataMismatch
    case noAdapter
    case noWrapper
    case noSigner
    case missingField(String)
    case missingTxId
}

// Self-registration: each broadcaster declares supported methods + how to build itself.
public protocol IOpenCryptoPayBroadcasterType {
    static var supportedChains: [String: BlockchainType] { get }
    static func make(method: String, token: Token) -> IOpenCryptoPayBroadcaster?
}
