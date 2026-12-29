import CryptoKit
import Foundation
import SolanaKit
import Testing
@testable import WalletCore
@testable import WalletSolana

/// What stops a sign-and-send whose request expired while the signer worked.
struct WCSolanaCheckedSignerTests {
    private let signer: SolanaKit.Signer

    init() throws {
        signer = try SolanaKit.Signer.instance(seed: SolanaRawSigningFixtures.seed)
    }

    @Test func signsWhenTheCheckPasses() async throws {
        let checked = WCSolanaCheckedSigner(signer: signer) {}

        let signed = try await SolanaKit.Kit.sign(rawTransaction: SolanaRawSigningFixtures.partiallySigned, with: checked)

        #expect(checked.publicKey == signer.publicKey)
        // Ed25519 signatures of CryptoKit are randomized: the signature is verified, not compared
        let message = SolanaRawSigningFixtures.partiallySigned.suffix(from: 1 + 2 * 64)
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: signer.publicKey)
        #expect(publicKey.isValidSignature(signed.signature, for: message))
    }

    /// The kit rethrows the error of the signer unchanged, and returns nothing to broadcast.
    @Test func failedCheckReachesTheCallerOfTheKit() async throws {
        let checked = WCSolanaCheckedSigner(signer: signer) { throw WCRequest.RequestError.expired }

        await #expect(throws: WCRequest.RequestError.expired) {
            try await SolanaKit.Kit.sign(rawTransaction: SolanaRawSigningFixtures.partiallySigned, with: checked)
        }
    }

    /// A request that expires while the signer works is caught: the check runs once the signature is there, not before.
    @Test func checkRunsAfterTheSignature() async throws {
        let stub = RecordingSigner()
        let checked = WCSolanaCheckedSigner(signer: stub) {
            if stub.isFinished {
                throw WCRequest.RequestError.expired
            }
        }

        await #expect(throws: WCRequest.RequestError.expired) { try await checked.sign(message: Data("message".utf8)) }
        #expect(stub.isFinished)
    }

    /// A batch stops at the first signature that ends after the deadline: the remaining transactions are not signed.
    @Test func batchStopsSigningOnceTheCheckFails() async throws {
        let counting = CountingSigner(signer: signer)
        let batch = Array(repeating: SolanaRawSigningFixtures.partiallySigned, count: 3)

        await #expect(throws: WCRequest.RequestError.expired) {
            try await WCSolanaSendHandler.signAll(rawTransactions: batch, signer: counting) {
                if counting.count > 0 {
                    throw WCRequest.RequestError.expired
                }
            }
        }
        #expect(counting.count == 1)
    }

    @Test func batchIsSignedWhileTheCheckPasses() async throws {
        let counting = CountingSigner(signer: signer)
        let batch = Array(repeating: SolanaRawSigningFixtures.partiallySigned, count: 3)

        let signed = try await WCSolanaSendHandler.signAll(rawTransactions: batch, signer: counting) {}

        #expect(signed.count == 3)
        #expect(counting.count == 3)
    }

    @Test func expiredRequestFailsTheCheck() async throws {
        var raw = try WCTestFixtures.request(method: "solana_signAndSendTransaction", chainId: "solana:5eykt4UsFv8P8NJdTREpY1vzqKqZKvdp")
        raw.expiryTimestamp = 0
        let request = WCRequest(payload: WCRequestPayload(request: raw, kind: .transaction, from: nil), verdict: .pass, dAppName: "dApp")
        let checked = WCSolanaCheckedSigner(signer: signer) { try request.checkExpiration() }

        await #expect(throws: WCRequest.RequestError.expired) { try await checked.sign(message: Data("message".utf8)) }
    }
}

/// Signs nothing real, and records that it finished.
private final class RecordingSigner: SolanaKit.ISigner, @unchecked Sendable {
    private let lock = NSLock()
    private var _isFinished = false

    let publicKey = Data(repeating: 1, count: 32)

    var isFinished: Bool {
        lock.withLock { _isFinished }
    }

    func sign(message _: Data) async throws -> Data {
        lock.withLock { _isFinished = true }
        return Data(repeating: 2, count: 64)
    }
}

/// Signs with the signer of the kit, and counts the signatures.
private final class CountingSigner: SolanaKit.ISigner, @unchecked Sendable {
    private let signer: SolanaKit.Signer
    private let lock = NSLock()
    private var _count = 0

    init(signer: SolanaKit.Signer) {
        self.signer = signer
    }

    var publicKey: Data {
        signer.publicKey
    }

    var count: Int {
        lock.withLock { _count }
    }

    func sign(message: Data) async throws -> Data {
        lock.withLock { _count += 1 }
        return try await signer.sign(message: message)
    }
}
