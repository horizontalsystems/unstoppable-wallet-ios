import Foundation
import StellarKit

/// Runs a check between the signature and what the kit does with it. `Kit.send(transactionEnvelope:signer:)` signs and
/// broadcasts in one call and rethrows the signer's error with nothing broadcast, so a check that throws here stops the
/// broadcast.
struct WCStellarCheckedSigner: StellarKit.ISigner {
    let signer: any StellarKit.ISigner
    let afterSign: @Sendable () throws -> Void

    var publicKey: Data {
        signer.publicKey
    }

    func sign(hash: Data) async throws -> Data {
        let signature = try await signer.sign(hash: hash)
        try afterSign()
        return signature
    }
}
