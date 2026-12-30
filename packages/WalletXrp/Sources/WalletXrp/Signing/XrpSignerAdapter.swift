import Foundation
import WalletCore
import XrpKit

/// Signs for XrpKit with the key of an account. One transaction is one call to the account's signer.
struct XrpSignerAdapter: XrpKit.ISigner {
    let signingKey: SigningKey
    let purpose: SigningContext.Purpose

    var publicKey: Data {
        signingKey.publicKey
    }

    /// `digest` is the SHA-512Half of a serialized transaction, made by the kit: signed as it is.
    func sign(digest: Data) async throws -> Data {
        do {
            return try await signingKey.sign(digest, scheme: .ecdsaCompact, purpose: purpose)
        } catch let error where error is CancellationError || error is AccountSignerError {
            throw error
        } catch {
            throw SigningError.signingFailed
        }
    }
}

extension XrpSignerAdapter {
    /// Any other failure of the account's signer. The original error is dropped: the text of a database error can carry the
    /// account id.
    enum SigningError: Error {
        case signingFailed
    }
}
