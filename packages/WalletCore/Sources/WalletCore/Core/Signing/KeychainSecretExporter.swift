final class KeychainSecretExporter: IAccountSecretExporter {
    private let secretReader: SecretReader

    init(secretReader: SecretReader) {
        self.secretReader = secretReader
    }

    func canExport(account: Account) -> Bool {
        account.hasSecret
    }

    func withSecret<T: Sendable>(
        of account: Account,
        reason: SecretExportReason,
        initiation: SecretInitiation,
        _ body: @escaping @Sendable (borrowing AccountSecret) throws -> T
    ) async throws -> T {
        guard account.hasSecret else {
            throw AccountSignerError.secretUnavailable
        }

        return try await secretReader.withSecret(accountId: account.id, purpose: .export(reason), initiation: initiation, body)
    }
}
