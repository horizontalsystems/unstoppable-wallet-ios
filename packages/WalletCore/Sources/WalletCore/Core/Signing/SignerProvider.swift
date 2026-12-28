/// The place where the secret source of an account is chosen. Today every account with a secret has the keychain one.
final class SignerProvider: ISignerProvider {
    private let secretReader: SecretReader
    private let publicKeyManager: AccountPublicKeyManager

    init(secretReader: SecretReader, publicKeyManager: AccountPublicKeyManager) {
        self.secretReader = secretReader
        self.publicKeyManager = publicKeyManager
    }

    func signer(for account: Account) -> (any IAccountSigner)? {
        guard account.hasSecret else {
            return nil
        }

        return SoftwareAccountSigner(
            accountId: account.id,
            secretReader: secretReader,
            storedPublicKey: { [publicKeyManager] in try publicKeyManager.storedPublicKey(accountId: $0, key: $1) },
            storeServedPublicKeys: { [publicKeyManager] in try publicKeyManager.store(accountId: $0, requests: $1, values: $2) }
        )
    }
}
