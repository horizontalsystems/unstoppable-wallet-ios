public protocol ISignerProvider: Sendable {
    /// `nil` for a watch account and for a passkey account: neither stores a secret.
    func signer(for account: Account) -> (any IAccountSigner)?
}
