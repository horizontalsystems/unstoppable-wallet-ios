import Foundation

/// Signs in software with a secret read for each call. It keeps no secret and no derived key, so its calls are independent
/// and may run concurrently.
final class SoftwareAccountSigner: IAccountSigner {
    private let accountId: String
    private let secretReader: SecretReader
    private let storedPublicKey: @Sendable (String, KeyRef) throws -> Data?
    private let storeServedPublicKeys: @Sendable (String, [PublicKeyRequest], [Data]) throws -> Void

    /// `storedPublicKey`: the public key the app holds for a key of the account, which the signing key must match; `nil` when
    /// there is none. A failed read fails the signing. `storeServedPublicKeys` gets the account id and the keys of a
    /// background request that was parked and served later.
    init(
        accountId: String,
        secretReader: SecretReader,
        storedPublicKey: @escaping @Sendable (String, KeyRef) throws -> Data?,
        storeServedPublicKeys: @escaping @Sendable (String, [PublicKeyRequest], [Data]) throws -> Void
    ) {
        self.accountId = accountId
        self.secretReader = secretReader
        self.storedPublicKey = storedPublicKey
        self.storeServedPublicKeys = storeServedPublicKeys
    }

    var capabilities: SignerCapabilities {
        SignerCapabilities(requiresUserInteraction: secretReader.requiresUserInteraction)
    }

    func publicKeys(for requests: [PublicKeyRequest], context: SigningContext, initiation: SecretInitiation) async throws -> [Data] {
        try validate(context: context)

        guard !requests.isEmpty else {
            return []
        }

        let accountId = accountId
        let storeServedPublicKeys = storeServedPublicKeys

        return try await secretReader.withSecret(
            accountId: accountId,
            purpose: .publicKeys(requests),
            initiation: initiation,
            onServedLater: { try storeServedPublicKeys(accountId, requests, $0) }
        ) { secret in
            let deriver = SoftwareKeyDeriver(secret: secret)
            return try requests.map { try deriver.publicKey($0) }
        }
    }

    func sign(_ requests: [SigningRequest], context: SigningContext) async throws -> [Data] {
        try validate(context: context)

        guard !requests.isEmpty else {
            return []
        }

        let storedPublicKeys = try Set(requests.map(\.key)).reduce(into: [KeyRef: Data]()) { $0[$1] = try storedPublicKey(accountId, $1) }

        return try await secretReader.withSecret(accountId: accountId, purpose: .sign(context), initiation: .user) { secret in
            try SoftwareKeyDeriver(secret: secret).sign(requests, storedPublicKeys: storedPublicKeys)
        }
    }

    private func validate(context: SigningContext) throws {
        guard context.accountId == accountId else {
            throw AccountSignerError.accountMismatch
        }
    }
}
