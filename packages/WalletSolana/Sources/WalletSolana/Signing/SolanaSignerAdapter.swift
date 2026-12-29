import Foundation
import SolanaKit
import WalletCore

/// Signs for SolanaKit with the key of an account. One message is one call to the account's signer.
struct SolanaSignerAdapter: SolanaKit.ISigner {
    let signingKey: SigningKey
    let purpose: SigningContext.Purpose

    var publicKey: Data {
        signingKey.publicKey
    }

    /// `message` is the serialized message of a transaction, or the bytes of an off-chain message: signed as they are.
    func sign(message: Data) async throws -> Data {
        try await signingKey.sign(message, scheme: .ed25519, purpose: purpose)
    }
}
