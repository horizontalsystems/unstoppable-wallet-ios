import WalletCore

/// The Stellar secret key of an account, for the app's Private Keys screen.
public enum StellarKeys {
    /// Whether the account holds a Stellar secret key: a watch account and an account of another chain hold none.
    public static func holdsSecretKey(accountType: AccountType) -> Bool {
        switch accountType {
        case .mnemonic, .stellarSecretKey: return true
        default: return false
        }
    }

    /// The secret seed the Private Keys screen shows; nil for an account that holds none.
    public static func secretSeed(accountType: AccountType) -> String? {
        StellarKitManager.secretSeed(accountType: accountType)
    }
}
