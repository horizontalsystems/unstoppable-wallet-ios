/// The words of an account and its passphrase, as the recovery phrase and backup screens show them. It is secret: a screen
/// holds it only while it is alive.
struct RecoveryPhrase {
    let words: [String]
    let passphrase: String?

    /// `nil` for a secret that is not a phrase.
    init?(secret: borrowing AccountSecret) {
        switch copy secret {
        case let .mnemonic(words, salt, _):
            self.words = words
            passphrase = salt.isEmpty ? nil : salt
        case let .moneroMnemonic(words, passphrase):
            self.words = words
            self.passphrase = passphrase.isEmpty ? nil : passphrase
        case .evmPrivateKey, .trcPrivateKey, .stellarSecretKey, .hdExtendedKey:
            return nil
        }
    }
}

/// Printing, dumping or interpolating a phrase shows nothing of it.
extension RecoveryPhrase: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String {
        "RecoveryPhrase(redacted)"
    }

    var debugDescription: String {
        description
    }

    var customMirror: Mirror {
        Mirror(self, children: [])
    }
}

extension IAccountSecretExporter {
    func recoveryPhrase(account: Account) async throws -> RecoveryPhrase? {
        try await withSecret(of: account, reason: .revealToUser) { RecoveryPhrase(secret: $0) }
    }
}
