import HsCryptoKit
import SolanaKit
import WalletConnectSign
import WalletCore

class WCSolanaSignMessageHandler: IWCSignMessageHandler {
    private let signerProvider: IWCSolanaSignerProvider
    private let responder: WCResponder

    init(signerProvider: IWCSolanaSignerProvider, responder: WCResponder) {
        self.signerProvider = signerProvider
        self.responder = responder
    }

    func handles(_ payload: WCRequestPayload) -> Bool {
        payload is WCSolanaSignMessagePayload
    }

    func sign(request: WCRequest) async throws {
        try request.checkExpiration()
        guard !request.isBlocked else { throw SignError.blocked }
        guard let payload = request.payload as? WCSolanaSignMessagePayload, let message = payload.message else {
            throw SignError.invalidPayload
        }
        guard let signer = signerProvider.signer else {
            throw SignError.noSigner
        }

        let signature = try await SolanaKit.Kit.sign(message: message, signer: signer)

        // the signer may have waited for the user
        try request.checkExpiration()
        try await responder.respond(request: payload, result: AnyCodable(any: ["signature": HsCryptoKit.Base58.encode(signature)]))
    }
}

extension WCSolanaSignMessageHandler {
    enum SignError: Error {
        case blocked
        case invalidPayload
        case noSigner
    }
}
