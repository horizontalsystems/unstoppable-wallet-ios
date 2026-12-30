import Crypto
import Foundation
import HdWalletKit

/// The secret of an account. It exists inside a `withSecret` scope or while an account is created or restored: it must not
/// be kept in a property beyond that, logged or persisted. Not `Sendable`, so that it stays where it was read.
public enum AccountSecret {
    case mnemonic(words: [String], salt: String, bip39Compliant: Bool)
    case evmPrivateKey(data: Data)
    case trcPrivateKey(data: Data)
    case stellarSecretKey(secretSeed: String)
    case hdExtendedKey(key: HDExtendedKey)
    case moneroMnemonic(words: [String], passphrase: String)
}

@available(*, unavailable)
extension AccountSecret: Sendable {}

extension AccountSecret {
    /// `nil` for the account types without a secret: watch accounts, a public extended key and a passkey account.
    init?(accountType: AccountType) {
        switch accountType {
        case let .mnemonic(words, salt, bip39Compliant):
            self = .mnemonic(words: words, salt: salt, bip39Compliant: bip39Compliant)
        case let .evmPrivateKey(data):
            self = .evmPrivateKey(data: data)
        case let .trcPrivateKey(data):
            self = .trcPrivateKey(data: data)
        case let .stellarSecretKey(secretSeed):
            self = .stellarSecretKey(secretSeed: secretSeed)
        case let .hdExtendedKey(key):
            guard case .private = key else {
                return nil
            }
            self = .hdExtendedKey(key: key)
        case let .moneroMnemonic(words, passphrase):
            self = .moneroMnemonic(words: words, passphrase: passphrase)
        case .passkeyOwned, .evmAddress, .tronAddress, .tonAddress, .solanaAddress, .stellarAccount, .xrpAddress, .nearAddress, .thorChainAddress,
             .mayaChainAddress, .btcAddress, .moneroWatchAccount, .zcashViewingKey:
            return nil
        }
    }
}

public extension AccountSecret {
    /// The BIP39 seed of a mnemonic, derived as its `bip39Compliant` flag says; `nil` for the other secrets.
    var mnemonicSeed: Data? {
        guard case let .mnemonic(words, salt, bip39Compliant) = self else {
            return nil
        }

        return bip39Compliant
            ? Mnemonic.seed(mnemonic: words, passphrase: salt)
            : Mnemonic.seedNonStandard(mnemonic: words, passphrase: salt)
    }
}

extension AccountSecret {
    /// The plain bytes a backup encrypts, which `AccountType.uniqueId()` hashes too. The format is shared with Android's
    /// BackupLocalModule and must stay byte-identical, so that backups restore across platforms.
    var serialized: Data {
        switch self {
        case let .mnemonic(words, salt, bip39Compliant):
            var description = words.joined(separator: " ")
            if !bip39Compliant {
                description += "&nonBip39Compliant"
            }
            if !salt.isEmpty {
                description += "@" + salt
            }
            return Data(description.utf8)
        case let .evmPrivateKey(data), let .trcPrivateKey(data):
            return data
        case let .stellarSecretKey(secretSeed):
            return Data(secretSeed.utf8)
        case let .hdExtendedKey(key):
            return key.serialized
        case let .moneroMnemonic(words, passphrase):
            var description = words.joined(separator: " ")
            if !passphrase.isEmpty {
                description += "@" + passphrase
            }
            return Data(description.utf8)
        }
    }

    /// The bytes of `AccountType.uniqueId()` of the account.
    var uniqueId: Data {
        Data(SHA512.hash(data: serialized))
    }
}

/// Printing, dumping or interpolating a secret shows nothing of it.
extension AccountSecret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "AccountSecret(redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: [])
    }
}

extension Account {
    /// Whether the account stores a secret that can sign.
    var hasSecret: Bool {
        if case .passkeyOwned = type {
            return false
        }

        return !watchAccount
    }
}
