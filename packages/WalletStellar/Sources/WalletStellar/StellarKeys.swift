import WalletCore

/// Which accounts have a row for their Stellar secret key on the app's Private Keys screen.
public enum StellarKeys {
    /// Whether the account holds a Stellar secret key: a watch account and an account of another chain hold none.
    public static func holdsSecretKey(accountType: AccountType) -> Bool {
        switch accountType {
        case .mnemonic, .stellarSecretKey: return true
        default: return false
        }
    }
}

public extension StellarPlugin {
    /// Reads the secret seed of the account from the exporter: secret key material, meant only for the Private Keys screen.
    /// `nil` when the account's secret has no Stellar key.
    func secretSeed(account: Account) async throws -> String? {
        try await secretExporter.withSecret(of: account, reason: .revealToUser) { StellarKitManager.secretSeed(secret: $0) }
    }
}
