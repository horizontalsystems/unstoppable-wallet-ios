import EvmKit
import Foundation
import HdWalletKit
import MarketKit
import TronKit

/// The whole backup-file format of an account lives here, mirroring Android's BackupLocalModule:
/// type names (AccountType.Abstract raw values), the bytes each type is written as, and the parsing
/// back. CHANGING OR ADDING A TYPE REQUIRES PARITY WITH ANDROID (getAccountTypeFromData /
/// getDataForEncryption) and keeps reading every format iOS wrote before; both are pinned by the
/// golden vectors in AccountTypeBackupCodecTests.
enum AccountTypeBackupCodec {
    /// what a parsed account brings besides its type; restore settings only exist for the Monero and Zcash watch accounts today
    struct Decoded {
        let accountType: AccountType
        let restoreSettings: [BlockchainType: RestoreSettings]

        init(_ accountType: AccountType, restoreSettings: [BlockchainType: RestoreSettings] = [:]) {
            self.accountType = accountType
            self.restoreSettings = restoreSettings
        }
    }

    /// Watch-account heights are bounded so a tampered plain-text value cannot send a wallet syncing into the future
    static let maxRestoreHeight = 100_000_000

    /// Android's BigInteger(1, data) accepts any length; a key must still be exactly 32 bytes here
    static func normalizedPrivateKey(_ data: Data) -> Data? {
        let stripped = Data(data.drop { $0 == 0 })

        guard !stripped.isEmpty, stripped.count <= 32 else {
            return nil
        }

        let key = Data(repeating: 0, count: 32 - stripped.count) + stripped
        return Secp256k1PrivateKey.isValid(key) ? key : nil
    }

    static func restoreHeight(_ string: String) -> Int? {
        guard let height = Int(string), height >= 0, height <= maxRestoreHeight else {
            return nil
        }

        return height
    }
}

extension AccountTypeBackupCodec {
    /// The data of an account that stores a secret. It exists only inside the export that encrypts it.
    static func data(secret: borrowing AccountSecret) -> Data {
        secret.serialized
    }

    /// The data of a watch account; an account that stores a secret is written with `data(secret:)`.
    /// Android writes a watch account's height into the account data and ignores the wallet's
    /// restore settings for it, so it has to be there for a file to restore on Android
    static func data(accountType: AccountType, watchHeight: Int) -> Data {
        switch accountType {
        case let .btcAddress(address, blockchainType, tokenType):
            return "\(address)|\(blockchainType.uid)|\(tokenType.id)".hs.data
        case let .tronAddress(address):
            return address.base58.hs.data
        case let .moneroWatchAccount(address, viewKey):
            return "\(address)|\(viewKey)|\(watchHeight)".hs.data
        case let .zcashViewingKey(ufvk):
            return "\(ufvk)|\(watchHeight)".hs.data
        default:
            return accountType.uniqueId(hashed: false)
        }
    }

    /// nil for data that does not parse, and for a phrase that fails BIP39 validation. A phrase the backup marks as not
    /// BIP39 compliant is not validated: it was a valid non-standard account of the app. It still needs at least one
    /// word that is not only whitespace.
    static func decode(data: Data, type: AccountType.Abstract) -> Decoded? {
        try? validatedDecode(data: data, type: type)
    }

    /// As `decode`, but a phrase that fails BIP39 validation throws the error the restore screen shows for it:
    /// `AppError.invalidWords` for a wrong word count, `AppError.wordsChecksum` otherwise. A phrase the backup marks as
    /// not BIP39 compliant decodes unvalidated, unless it has no words other than whitespace, which throws
    /// `AppError.invalidWords(count: 0)`, or a word with a comma, which throws `AppError.wordsChecksum`: the words are stored
    /// joined by commas and would be read back as others. A Monero phrase with a comma in a word throws the same error.
    static func validatedDecode(data: Data, type: AccountType.Abstract) throws -> Decoded? {
        let string = String(decoding: data, as: UTF8.self)

        switch type {
        case .mnemonic:
            let (wordsWithCompliant, salt) = split(string, separator: "@")
            let (wordList, bip39CompliantString) = split(wordsWithCompliant, separator: "&")
            let words = wordList.split(separator: " ").map(String.init)

            let bip39Compliant = bip39CompliantString.isEmpty

            if bip39Compliant {
                try validate(words: words)
            } else if words.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                // the seed of a phrase with no words, or only whitespace, is guessable, so its keys are known to everyone
                throw AppError.invalidWords(count: 0)
            } else if words.contains(where: { $0.contains(",") }) {
                throw AppError.wordsChecksum
            }

            return Decoded(.mnemonic(words: words, salt: salt, bip39Compliant: bip39Compliant))
        case .evmPrivateKey:
            return normalizedPrivateKey(data).map { Decoded(.evmPrivateKey(data: $0)) }
        case .trcPrivateKey:
            return normalizedPrivateKey(data).map { Decoded(.trcPrivateKey(data: $0)) }
        case .stellarSecretKey:
            return Decoded(.stellarSecretKey(secretSeed: string))
        case .passkeyOwned:
            return nil // device-bound passkey + separate local storage: not restorable from a portable backup
        case .hdExtendedKey:
            return (try? HDExtendedKey(data: data)).map { Decoded(.hdExtendedKey(key: $0)) }
        case .btcAddress:
            return btcAddress(string: string)
        case .evmAddress:
            return (try? EvmKit.Address(hex: string)).map { Decoded(.evmAddress(address: $0)) }
        case .tronAddress:
            return tronAddress(string: string)
        case .tonAddress:
            return Decoded(.tonAddress(address: string))
        case .solanaAddress:
            return Decoded(.solanaAddress(address: string))
        case .stellarAccount:
            return Decoded(.stellarAccount(accountId: string))
        case .xrpAddress:
            // Android stores an X-address verbatim; the account is the classic address behind it, read by the
            // plugin's watch rule as when the same address is added by hand. With no XRP plugin it is kept as stored.
            return Decoded(pluginWatchAccountType(blockchainType: .xrp, address: string) ?? .xrpAddress(address: string))
        case .nearAddress:
            return Decoded(.nearAddress(address: string))
        case .thorChainAddress:
            // Android stores the address as typed; the plugin's watch rule gives the canonical lowercase form, which keeps
            // it one account, and skips an address that does not parse. With no plugin the address is kept unchecked,
            // lowercased: a bech32 address is written all in one case and its canonical form is lowercase
            return validatedPluginWatchAccountType(blockchainType: .thorChain, address: string, unvalidated: .thorChainAddress(address: string.lowercased())).map { Decoded($0) }
        case .mayaChainAddress:
            return validatedPluginWatchAccountType(blockchainType: .mayaChain, address: string, unvalidated: .mayaChainAddress(address: string.lowercased())).map { Decoded($0) }
        case .moneroWatchAccount:
            return moneroWatchAccount(string: string)
        case .zcashViewingKey:
            return zcashViewingKey(string: string)
        case .moneroMnemonic:
            let (wordList, passphrase) = split(string, separator: "@")
            let words = wordList.split(separator: " ").map(String.init)

            guard words.count == 25 else {
                return nil
            }

            guard !words.contains(where: { $0.contains(",") }) else {
                throw AppError.wordsChecksum
            }

            return Decoded(.moneroMnemonic(words: words, passphrase: passphrase))
        }
    }

    /// The check the restore screen runs on typed words, so a backup cannot create an account the screen would reject.
    private static func validate(words: [String]) throws {
        do {
            try Mnemonic.validate(words: words)
        } catch let Mnemonic.ValidationError.invalidWords(count) {
            throw AppError.invalidWords(count: count)
        } catch {
            throw AppError.wordsChecksum
        }
    }

    /// The watch account the registered plugin of `blockchainType` reads `address` as; nil when there is none.
    private static func pluginWatchAccountType(blockchainType: BlockchainType, address: String) -> AccountType? {
        try? Core.instance?.registry.accountCapability(for: blockchainType)?.watchAccountType(address: Address(raw: address, blockchainType: blockchainType))
    }

    /// The plugin's watch rule applied to `address`: nil when the address does not parse. With no plugin for
    /// `blockchainType`, `unvalidated` as the caller gives it.
    private static func validatedPluginWatchAccountType(blockchainType: BlockchainType, address: String, unvalidated: AccountType) -> AccountType? {
        guard let capability = Core.instance?.registry.accountCapability(for: blockchainType) else {
            return unvalidated
        }

        return try? capability.watchAccountType(address: Address(raw: address, blockchainType: blockchainType))
    }

    private static func btcAddress(string: String) -> Decoded? {
        let android = string.components(separatedBy: "|")

        let address: String
        let blockchainTypeUid: String
        let tokenTypeValue: String

        if android.count == 3 {
            (address, blockchainTypeUid, tokenTypeValue) = (android[0], android[1], android[2])
        } else {
            // the format iOS wrote until this change: "address&uid|tokenId"
            let (iosAddress, details) = split(string, separator: "&")
            let iosParts = details.components(separatedBy: "|")

            guard iosParts.count == 2 else {
                return nil
            }

            (address, blockchainTypeUid, tokenTypeValue) = (iosAddress, iosParts[0], iosParts[1])
        }

        let blockchainType = BlockchainType(uid: blockchainTypeUid)

        guard blockchainType.descriptor?.family == BlockchainDescriptor.bitcoinFamily, !address.isEmpty,
              let tokenType = TokenType(id: tokenTypeValue)
        else {
            return nil
        }

        return Decoded(.btcAddress(address: address, blockchainType: blockchainType, tokenType: tokenType))
    }

    private static func tronAddress(string: String) -> Decoded? {
        // Android writes base58; iOS wrote the raw hex until this change
        if let address = try? TronKit.Address(address: string) {
            return Decoded(.tronAddress(address: address))
        }

        guard let hexData = string.hs.hexData, let address = try? TronKit.Address(raw: hexData) else {
            return nil
        }

        return Decoded(.tronAddress(address: address))
    }

    private static func moneroWatchAccount(string: String) -> Decoded? {
        let components = string.components(separatedBy: "|")

        guard components.count == 2 || components.count == 3, !components[0].isEmpty, !components[1].isEmpty else {
            return nil
        }

        let accountType = AccountType.moneroWatchAccount(address: components[0], viewKey: components[1])

        // three parts mean Android's format, where the height in the file is the only one Android honours;
        // two parts are the files iOS wrote between 2026-01 and this change, whose height sits in the
        // wallet's plain-text settings and is taken from there
        guard components.count == 3 else {
            return Decoded(accountType)
        }

        // the account data is authenticated, the wallet's settings are not, so a third part wins even
        // when it is 0 or unusable — it is the only height Android itself honours
        let height = restoreHeight(components[2]) ?? 0

        return Decoded(accountType, restoreSettings: [.monero: [.birthdayHeight: String(height)]])
    }

    private static func zcashViewingKey(string: String) -> Decoded? {
        let components = string.components(separatedBy: "|")

        guard components.count == 2, !components[0].isEmpty else {
            return nil
        }

        // a key the Zcash plugin cannot decode would restore an account that never syncs; with no Zcash plugin the
        // key is kept as written, so every account still decodes
        if let capability = Core.instance?.registry.accountCapability(for: .zcash), capability.watchAccountType(viewingKey: components[0]) == nil {
            return nil
        }

        // an unusable height restores from 0, which the adapter raises to Sapling activation
        let height = restoreHeight(components[1]) ?? 0

        return Decoded(.zcashViewingKey(ufvk: components[0]), restoreSettings: [.zcash: [.birthdayHeight: String(height)]])
    }

    private static func split(_ string: String, separator: String) -> (String, String) {
        if let index = string.firstIndex(of: Character(separator)) {
            return (String(string.prefix(upTo: index)), String(string.suffix(from: string.index(after: index))))
        }

        return (string, "")
    }
}

extension AccountTypeBackupCodec {
    static func decrypt(crypto: BackupCrypto, type: AccountType.Abstract, passphrase: String) throws -> Decoded {
        let data = try crypto.decrypt(passphrase: passphrase)

        guard let decoded = try validatedDecode(data: data, type: type) else {
            throw CloudRestoreBackupListModule.RestoreError.invalidBackup
        }

        return decoded
    }
}

/// Names Android writes; the names iOS wrote before are still read. CHANGING THESE BREAKS EVERY
/// EXISTING BACKUP FILE — see the note at the top of this file.
extension AccountType.Abstract {
    private static let legacyNames: [String: AccountType.Abstract] = [
        "stellar_secret_key": .stellarSecretKey,
        "stellar_account": .stellarAccount,
        "btc_address_key": .btcAddress,
    ]

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)

        guard let value = AccountType.Abstract(rawValue: raw) ?? Self.legacyNames[raw] else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown account type: \(raw)")
        }

        self = value
    }
}
