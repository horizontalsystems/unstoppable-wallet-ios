import WalletCore

/// The spend and the view key of a Monero wallet.
public struct MoneroKeyPair: Sendable {
    public let spendKey: String
    public let viewKey: String
}

/// Printing, dumping or interpolating the keys shows nothing of them.
extension MoneroKeyPair: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "MoneroKeyPair(redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: [])
    }
}

/// The public keys of the Monero wallet behind an account type, for the host's key screens. Any thread.
public enum MoneroKeys {
    /// `nil` for an account type that has no Monero wallet, and when the kit cannot derive the keys. They are not stored, so
    /// they are derived from the account's secret.
    public static func publicKeys(accountType: AccountType) -> MoneroKeyPair? {
        guard let wallet = MoneroAdapter.wallet(accountType: accountType) else {
            return nil
        }

        return MoneroAdapter.keyPair(wallet: wallet, isPrivate: false)
    }
}

public extension MoneroPlugin {
    /// Reads the private keys of the account's wallet from the exporter: secret key material, meant only for the host's
    /// private keys screen. `nil` when the account's secret has no Monero wallet, and when the kit cannot derive the keys.
    func privateKeys(account: Account) async throws -> MoneroKeyPair? {
        try await secretExporter.withSecret(of: account, reason: .revealToUser) { secret in
            guard let wallet = MoneroAdapter.wallet(secret: secret) else {
                return nil
            }

            return MoneroAdapter.keyPair(wallet: wallet, isPrivate: true)
        }
    }
}
