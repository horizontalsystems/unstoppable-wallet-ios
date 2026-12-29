import Foundation
import HsCryptoKit
import MarketKit
import SolanaKit
import WalletConnectSign
import WalletCore

class WCSolanaSendHandler {
    private let payload: WCSolanaTransactionPayload
    private let request: WCRequest
    private let solanaKit: SolanaKit.Kit
    private let signerProvider: () throws -> any SolanaKit.ISigner
    private let responder: WCResponder
    private let accountName: String?

    let baseToken: Token

    init(payload: WCSolanaTransactionPayload, request: WCRequest, baseToken: Token, solanaKit: SolanaKit.Kit, signerProvider: @escaping () throws -> any SolanaKit.ISigner, responder: WCResponder, accountName: String?) {
        self.accountName = accountName
        self.payload = payload
        self.request = request
        self.baseToken = baseToken
        self.solanaKit = solanaKit
        self.signerProvider = signerProvider
        self.responder = responder
    }
}

extension WCSolanaSendHandler: ISendHandler {
    func sendData(transactionSettings _: TransactionSettings?) async throws -> ISendData {
        makeSendData()
    }

    /// Fully synchronous (fee is a local compute, balance is cached), so the preview and the real send
    /// produce the same data — the sheet opens complete with no spinner or resize.
    private func makeSendData() -> ISendData {
        let fees = payload.rawTransactions.compactMap { try? SolanaKit.Kit.estimateFee(rawTransaction: $0) }
        let fee: Decimal? = fees.count == payload.rawTransactions.count ? fees.reduce(0, +) : nil

        var transactionError: Error?
        if !payload.isSignOnly, let fee, solanaKit.balance < fee {
            transactionError = TransactionError.insufficientBalance(balance: solanaKit.balance)
        }

        let inner = WCSolanaSendData(token: baseToken, payload: payload, fee: fee, transactionError: transactionError)
        return WCSendData(inner: inner, request: request, accountName: accountName)
    }

    func send(data _: ISendData) async throws {
        try request.checkExpiration()
        guard !request.isBlocked else { throw SendError.blocked }
        // the key is not read here: the adapter signs when the kit asks
        let signer = try signerProvider()

        switch payload.method {
        case WCSolanaTransactionPayload.signMethod:
            guard let raw = payload.rawTransactions.first else {
                throw SendError.invalidData
            }
            let signed = try await SolanaKit.Kit.sign(rawTransaction: raw, with: signer)
            let result = ["transaction": signed.transaction.base64EncodedString(), "signature": HsCryptoKit.Base58.encode(signed.signature)]

            // the signer may have waited for the user
            try request.checkExpiration()
            try await responder.respond(request: payload, result: AnyCodable(any: result))

        case WCSolanaTransactionPayload.signAllMethod:
            let signed = try await Self.signAll(rawTransactions: payload.rawTransactions, signer: signer) { [request] in try request.checkExpiration() }
            try await responder.respond(request: payload, result: AnyCodable(any: ["transactions": signed]))

        case WCSolanaTransactionPayload.signAndSendMethod:
            guard let raw = payload.rawTransactions.first else {
                throw SendError.invalidData
            }
            // the kit's broadcast path signs the fee-payer slot only
            guard try payload.requiredSigners.first?.first == SolanaKit.Signer.address(publicKey: signer.publicKey).base58 else {
                throw SendError.walletIsNotFeePayer
            }
            // the signer may have waited for the user: an expired request is not broadcast
            let checkedSigner = WCSolanaCheckedSigner(signer: signer) { [request] in try request.checkExpiration() }
            let fullTransaction = try await solanaKit.sendRawTransaction(rawTransaction: raw, signer: checkedSigner)
            try await responder.respond(request: payload, result: AnyCodable(any: ["signature": fullTransaction.transaction.hash]))

        default:
            throw SendError.invalidData
        }
    }
}

extension WCSolanaSendHandler {
    /// Signs the transactions of a batch one by one, as base64. `check` runs before each signature and after the last one:
    /// the signer may have waited for the user, and nothing more is signed for a request that expired meanwhile.
    static func signAll(rawTransactions: [Data], signer: any SolanaKit.ISigner, check: () throws -> Void) async throws -> [String] {
        var signed = [String]()

        for raw in rawTransactions {
            try check()
            try await signed.append(SolanaKit.Kit.sign(rawTransaction: raw, with: signer).transaction.base64EncodedString())
        }

        try check()
        return signed
    }
}

extension WCSolanaSendHandler: IWCPreviewSendHandler {
    func previewSendData() -> ISendData? {
        makeSendData()
    }
}

extension WCSolanaSendHandler {
    enum SendError: Error {
        case blocked
        case invalidData
        case walletIsNotFeePayer
    }

    enum TransactionError: Error {
        case insufficientBalance(balance: Decimal)
    }
}
