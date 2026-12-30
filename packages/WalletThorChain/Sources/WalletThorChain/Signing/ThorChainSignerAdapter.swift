import Foundation
import ThorChainKit
import WalletCore

/// Signs for ThorChainKit with the key of an account. One digest is one call to the account's signer.
struct ThorChainSignerAdapter: ThorChainKit.ISigner {
    let signingKey: SigningKey
    let purpose: SigningContext.Purpose

    /// 33 bytes: the kit puts it into the transaction and compares its address with the sender.
    var compressedPublicKey: Data {
        signingKey.publicKey
    }

    /// `digest` is the SHA-256 of the sign document, made by the kit. The kit takes 64 bytes `r | s` with a low `s`.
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

extension ThorChainSignerAdapter {
    /// Any other failure of the account's signer. The original error is dropped: the text of a database error can carry the
    /// account id.
    enum SigningError: Error {
        case signingFailed
    }
}
