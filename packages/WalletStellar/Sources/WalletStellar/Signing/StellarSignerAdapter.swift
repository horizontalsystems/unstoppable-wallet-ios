import Foundation
import StellarKit
import WalletCore

/// Signs for StellarKit with the key of an account. One transaction is one call to the account's signer.
struct StellarSignerAdapter: StellarKit.ISigner {
    let signingKey: SigningKey
    let purpose: SigningContext.Purpose

    var publicKey: Data {
        signingKey.publicKey
    }

    /// `hash` is the 32-byte hash of a transaction, made by the kit: signed as it is.
    func sign(hash: Data) async throws -> Data {
        do {
            return try await signingKey.sign(hash, scheme: .ed25519, purpose: purpose)
        } catch let error where error is CancellationError || error is AccountSignerError {
            throw error
        } catch {
            throw SigningError.signingFailed
        }
    }
}

extension StellarSignerAdapter {
    /// Any other failure of the account's signer. The original error is dropped: the text of a database error can carry the
    /// account id.
    enum SigningError: Error {
        case signingFailed
    }
}
