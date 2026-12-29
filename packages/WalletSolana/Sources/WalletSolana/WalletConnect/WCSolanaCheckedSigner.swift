import Foundation
import SolanaKit

/// Runs a check between the signature and what the kit does with it. `Kit.sendRawTransaction` signs and broadcasts in one
/// call and rethrows the signer's error with nothing broadcast, so a check that throws here stops the broadcast.
struct WCSolanaCheckedSigner: SolanaKit.ISigner {
    let signer: any SolanaKit.ISigner
    let afterSign: @Sendable () throws -> Void

    var publicKey: Data {
        signer.publicKey
    }

    func sign(message: Data) async throws -> Data {
        let signature = try await signer.sign(message: message)
        try afterSign()
        return signature
    }
}
