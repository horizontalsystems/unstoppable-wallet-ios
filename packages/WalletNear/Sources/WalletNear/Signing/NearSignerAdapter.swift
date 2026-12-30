import Foundation
import NearKit
import WalletCore

/// Signs for NearKit with the key of an account. One message is one call to the account's signer.
struct NearSignerAdapter: NearKit.ISigner {
    let signingKey: SigningKey
    let purpose: SigningContext.Purpose

    var publicKey: Data {
        signingKey.publicKey
    }

    /// `message` is the SHA-256 of a Borsh transaction or of a NEP-413 payload, made by the kit: signed as it is.
    func sign(message: Data) async throws -> Data {
        do {
            return try await signingKey.sign(message, scheme: .ed25519, purpose: purpose)
        } catch let error where error is CancellationError || error is AccountSignerError {
            throw error
        } catch {
            throw SigningError.signingFailed
        }
    }
}

extension NearSignerAdapter {
    /// Any other failure of the account's signer. The original error is dropped: the text of a database error can carry the
    /// account id.
    enum SigningError: Error {
        case signingFailed
    }
}
