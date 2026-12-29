import EvmKit
import Foundation

/// Signs the digests of EvmKit with the key of an account. One digest is one call to the account's signer.
struct EvmSignerAdapter: EvmKit.ISigner {
    let signingKey: SigningKey
    let purpose: SigningContext.Purpose

    var publicKey: Data {
        signingKey.publicKey
    }

    func sign(digest: Data) async throws -> Data {
        try await signingKey.sign(digest, scheme: .ecdsaRecoverable, purpose: purpose)
    }
}
