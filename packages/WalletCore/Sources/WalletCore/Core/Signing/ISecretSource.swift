/// Why a secret is read.
enum SecretPurpose: Hashable {
    case sign(SigningContext)
    case publicKeys([PublicKeyRequest])
    case export(SecretExportReason)
}

/// Reads the secret of an account for the time of one call. Callers go through `SecretReader`, which applies the rule for
/// background reads.
protocol ISecretSource: Sendable {
    /// Whether a read needs an action of the user.
    var requiresUserInteraction: Bool { get }

    /// Throws `AccountSignerError.secretUnavailable` when the secret cannot be read. `body` is synchronous, so the secret cannot
    /// outlive a suspension.
    func withSecret<T: Sendable>(
        accountId: String,
        purpose: SecretPurpose,
        initiation: SecretInitiation,
        _ body: (borrowing AccountSecret) throws -> T
    ) async throws -> T
}
