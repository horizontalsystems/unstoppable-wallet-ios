import Foundation
import MoneroKit
import WalletCore

/// Monero's 25-word (Electrum-style) phrase, which the restore screen accepts besides BIP39.
struct MoneroMnemonicWordList: MnemonicWordList {
    var wordCount: Int {
        MoneroMnemonic.wordCount
    }

    func isValid(word: String, partial: Bool) -> Bool {
        MoneroMnemonic.isValid(word: word, partial: partial)
    }

    func suggestions(prefix: String) -> [String] {
        MoneroMnemonic.suggestions(prefix: prefix)
    }

    func validateChecksum(words: [String]) throws {
        try MoneroMnemonic.validateChecksum(words: words)
    }

    func accountType(words: [String], passphrase rawPassphrase: String) -> AccountType {
        // A whitespace-only passphrase collapses to empty: backup serialization drops blank
        // passphrases, so a whitespace-only seed offset would silently restore a different
        // wallet after a backup round-trip. Matches the Android implementation.
        let resolvedPassphrase = rawPassphrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : rawPassphrase

        return .moneroMnemonic(
            words: words.map(\.decomposedStringWithCompatibilityMapping),
            passphrase: resolvedPassphrase
        )
    }
}
