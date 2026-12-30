import BitcoinCore
import Foundation
import WalletCore

/// Signs the inputs of a transaction for BitcoinCore. A transaction is one call to the account's signer: one read of the
/// secret, whatever the number of inputs.
struct BitcoinInputSignerAdapter: ITransactionInputSigner {
    let signer: any IAccountSigner
    let keys: BitcoinAccountKeys
    let accountId: String
    let blockchainUid: String

    func sign(_ requests: [InputSigningRequest]) async throws -> [Data] {
        guard !requests.isEmpty else {
            return []
        }

        let signingRequests = requests.map { request in
            SigningRequest(
                key: keys.childKey(account: request.account, external: request.external, index: request.index),
                scheme: request.scheme.signatureScheme,
                payload: request.digest,
                // The keys below an account key have no stored public key: this is the only check that the secret gives the
                // key the kit built the input for.
                expectedPublicKey: request.publicKey
            )
        }

        do {
            return try await signer.sign(signingRequests, context: SigningContext(accountId: accountId, blockchainUid: blockchainUid, purpose: .transaction))
        } catch let error where error is CancellationError || error is AccountSignerError {
            throw error
        } catch {
            throw SigningError.signingFailed
        }
    }
}

extension BitcoinInputSignerAdapter {
    /// Any other failure of the account's signer. The original error is dropped: the text of a database error can carry the
    /// account id.
    enum SigningError: Error {
        case signingFailed
    }
}

private extension InputSigningRequest.Scheme {
    var signatureScheme: SignatureScheme {
        switch self {
        case .ecdsa: return .ecdsaCompact
        case .schnorrTaprootKeyPath: return .schnorrTaprootKeyPath
        }
    }
}
