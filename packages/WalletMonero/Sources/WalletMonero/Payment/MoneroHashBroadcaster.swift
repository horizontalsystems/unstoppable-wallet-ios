import Foundation
import MarketKit
import WalletCore

/// Type B: broadcasts via MoneroKit, returns txID.
class MoneroHashBroadcaster: IOpenCryptoPayBroadcaster {
    private let token: Token

    init(token: Token) {
        self.token = token
    }

    func broadcast(data: ISendData) async throws -> OpenCryptoPayBroadcastResult {
        guard let moneroData = data as? MoneroSendHandler.SendData else {
            throw OpenCryptoPayBroadcastError.dataMismatch
        }
        // The transaction the confirmation showed, as it was built: nothing is built again here.
        let hashes = try await moneroData.commit()
        guard let hash = hashes.first else {
            throw OpenCryptoPayBroadcastError.missingTxId
        }
        return .init(proof: .tx(hash), transactionHash: hash)
    }
}

extension MoneroHashBroadcaster: IOpenCryptoPayBroadcasterType {
    static let supportedChains: [String: BlockchainType] = ["Monero": .monero]

    static func make(method: String, token: Token) -> IOpenCryptoPayBroadcaster? {
        guard supportedChains.keys.contains(method) else { return nil }
        return MoneroHashBroadcaster(token: token)
    }
}
