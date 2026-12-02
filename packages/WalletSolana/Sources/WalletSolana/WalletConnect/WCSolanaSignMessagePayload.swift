import Foundation
import WalletConnectSign
import WalletCore

class WCSolanaSignMessagePayload: WCRequestPayload {
    static let method = "solana_signMessage"

    private let messageData: Data

    init(request: Request, publicKey: String, message: Data) {
        messageData = message
        super.init(request: request, kind: .signMessage, from: publicKey)
    }

    override var message: Data? {
        messageData
    }

    override var readableMessage: String {
        String(data: messageData, encoding: .utf8) ?? messageData.hs.hexString
    }
}
