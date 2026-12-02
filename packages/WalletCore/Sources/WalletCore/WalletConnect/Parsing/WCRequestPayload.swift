import BigInt
import Foundation
import WalletConnectSign

open class WCRequestPayload {
    public enum Kind {
        case transaction
        case signMessage
        case direct
    }

    public let id: RPCID
    public let topic: String
    public let method: String
    public let chainId: Blockchain
    public let expiryTimestamp: UInt64?
    public let kind: Kind
    public let from: String?

    public init(request: Request, kind: Kind, from: String?) {
        id = request.id
        topic = request.topic
        method = request.method
        chainId = request.chainId
        expiryTimestamp = request.expiryTimestamp
        self.kind = kind
        self.from = from
    }

    /// true when the result goes back to the dApp without broadcasting
    open var isSignOnly: Bool {
        false
    }

    var to: String? {
        nil
    }

    var value: BigUInt? {
        nil
    }

    var data: Data? {
        nil
    }

    open var message: Data? {
        nil
    }

    /// The message as the sign screen shows it; nil when the payload is not a message to sign.
    /// Defaults to the signed bytes (UTF-8, else hex) so an override of `message` alone never shows an empty message.
    open var readableMessage: String? {
        message.map { String(data: $0, encoding: .utf8) ?? $0.hs.hexString }
    }

    var decodedSwapInfo: WCSwapInfo? {
        nil
    }

    func makeSendData() -> SendData? {
        nil
    }
}
