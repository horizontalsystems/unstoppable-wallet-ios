import Foundation
import TronKit

/// Signs the transaction hashes of TronKit with the key of an account. One hash is one call to the account's signer.
struct TronSignerAdapter: TronKit.ISigner {
    let signingKey: SigningKey

    var publicKey: Data {
        signingKey.publicKey
    }

    func sign(digest: Data) async throws -> Data {
        try await signingKey.sign(digest, scheme: .ecdsaRecoverable, purpose: .transaction)
    }
}
