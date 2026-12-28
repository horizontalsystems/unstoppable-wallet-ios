public enum SecretExportReason: Hashable, Sendable {
    case revealToUser
    case backup
    /// A kit whose native wallet takes the seed itself.
    case nativeWalletBootstrap(blockchainUid: String)
    /// Reserved: a kit that takes the seed for one spend.
    case transientSpend(blockchainUid: String)
}

/// The raw secret of an account, for the flows that cannot do without it: showing it, backing it up and the kits that sign
/// inside a native wallet. Everything else signs through `IAccountSigner`.
public protocol IAccountSecretExporter: Sendable {
    func canExport(account: Account) -> Bool

    /// `body` is the only place where the secret exists; what it returns must not outlive the screen or the call that needs
    /// it. Returning or capturing the secret itself is not prevented by the compiler: not doing so is a convention for the
    /// callers and their reviewers. `body` runs off the main thread. A parked `.background` read throws `AccountSignerError.interactionRequired`, and `body`
    /// runs later, inside the next read the user starts for the account.
    func withSecret<T: Sendable>(
        of account: Account,
        reason: SecretExportReason,
        initiation: SecretInitiation,
        _ body: @escaping @Sendable (borrowing AccountSecret) throws -> T
    ) async throws -> T
}

public extension IAccountSecretExporter {
    func withSecret<T: Sendable>(
        of account: Account,
        reason: SecretExportReason,
        _ body: @escaping @Sendable (borrowing AccountSecret) throws -> T
    ) async throws -> T {
        try await withSecret(of: account, reason: reason, initiation: .user, body)
    }
}
