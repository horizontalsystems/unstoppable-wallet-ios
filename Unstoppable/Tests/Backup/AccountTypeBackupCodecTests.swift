import CryptoKit
import Foundation
import HdWalletKit
import HsExtensions
import MarketKit
import Testing
import TronKit
@testable import WalletCore

/// Golden vectors shared with Android: the bytes on the left are what BackupLocalModule writes and reads.
/// A new account type must appear here, or the name table test below fails.
struct AccountTypeBackupCodecTests {
    // MARK: names

    @Test func writesAndroidNames() {
        #expect(AccountType.Abstract.stellarSecretKey.rawValue == "secret_key")
        #expect(AccountType.Abstract.stellarAccount.rawValue == "stellar_address")
        #expect(AccountType.Abstract.btcAddress.rawValue == "bitcoin_address")
    }

    @Test func everyNameIsPinned() {
        let expected: [AccountType.Abstract: String] = [
            .mnemonic: "mnemonic",
            .evmPrivateKey: "private_key",
            .trcPrivateKey: "tron_private_key",
            .stellarSecretKey: "secret_key",
            .passkeyOwned: "passkey_owned",
            .evmAddress: "evm_address",
            .tronAddress: "tron_address",
            .tonAddress: "ton_address",
            .solanaAddress: "solana_address",
            .stellarAccount: "stellar_address",
            .xrpAddress: "xrp_address",
            .nearAddress: "near_address",
            .thorChainAddress: "thorchain_address",
            .mayaChainAddress: "mayachain_address",
            .hdExtendedKey: "hd_extended_key",
            .btcAddress: "bitcoin_address",
            .moneroWatchAccount: "monero_watch_account",
            .zcashViewingKey: "zcash_viewing_key",
            .moneroMnemonic: "monero_mnemonic",
        ]

        for type in AccountType.Abstract.allCases {
            #expect(expected[type] == type.rawValue, "account type \(type) is missing from the pinned name table")
        }
    }

    @Test func readsLegacyIosNames() throws {
        #expect(try decodeAbstract("secret_key") == .stellarSecretKey)
        #expect(try decodeAbstract("stellar_secret_key") == .stellarSecretKey)
        #expect(try decodeAbstract("stellar_address") == .stellarAccount)
        #expect(try decodeAbstract("stellar_account") == .stellarAccount)
        #expect(try decodeAbstract("bitcoin_address") == .btcAddress)
        #expect(try decodeAbstract("btc_address_key") == .btcAddress)
        #expect(try decodeAbstract("thorchain_address") == .thorChainAddress)
        #expect(try decodeAbstract("mayachain_address") == .mayaChainAddress)
        #expect(throws: (any Error).self) { try decodeAbstract("unknown_address") }
    }

    // MARK: private keys

    @Test func normalizesAndroidPrivateKeys() {
        let key = Data(repeating: 0x8F, count: 32) // high bit set: Android writes 33 bytes

        #expect(AccountTypeBackupCodec.normalizedPrivateKey(key) == key)
        #expect(AccountTypeBackupCodec.normalizedPrivateKey(Data([0]) + key) == key)

        let short = Data(repeating: 0x11, count: 31) // Android drops a leading zero byte
        #expect(AccountTypeBackupCodec.normalizedPrivateKey(short) == Data([0]) + short)
    }

    @Test func rejectsKeysOutsideTheCurve() {
        #expect(AccountTypeBackupCodec.normalizedPrivateKey(Data()) == nil)
        #expect(AccountTypeBackupCodec.normalizedPrivateKey(Data(repeating: 0, count: 32)) == nil)
        #expect(AccountTypeBackupCodec.normalizedPrivateKey(Data(repeating: 0xFF, count: 32)) == nil) // ≥ order
        #expect(AccountTypeBackupCodec.normalizedPrivateKey(Data(repeating: 0x8F, count: 33)) == nil) // no leading zero
    }

    @Test func decodesPrivateKeyOfEitherLength() throws {
        let key = Data(repeating: 0x8F, count: 32)

        guard case let .evmPrivateKey(data) = try decoded(Data([0]) + key, .evmPrivateKey).accountType else {
            Issue.record("not an evm private key")
            return
        }

        #expect(data == key)
        #expect(AccountTypeBackupCodec.decode(data: Data(repeating: 0, count: 32), type: .trcPrivateKey) == nil)
    }

    // MARK: BTC

    @Test func decodesBothBtcFormats() throws {
        let android = "bc1qtest|bitcoin|derived:bip84"
        let legacy = "bc1qtest&bitcoin|derived:bip84"

        for string in [android, legacy] {
            guard case let .btcAddress(address, blockchainType, tokenType) = try decoded(string.hs.data, .btcAddress).accountType else {
                Issue.record("not a btc address for \(string)")
                return
            }

            #expect(address == "bc1qtest")
            #expect(blockchainType == .bitcoin)
            #expect(tokenType == .derived(derivation: .bip84))
        }
    }

    @Test func writesBtcInAndroidFormat() {
        let accountType = AccountType.btcAddress(address: "bc1qtest", blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84))
        let data = AccountTypeBackupCodec.data(accountType: accountType, watchHeight: 0)

        #expect(String(decoding: data, as: UTF8.self) == "bc1qtest|bitcoin|derived:bip84")
    }

    @Test func rejectsBtcOnAnotherChain() {
        #expect(AccountTypeBackupCodec.decode(data: "0xtest|ethereum|native".hs.data, type: .btcAddress) == nil)
        #expect(AccountTypeBackupCodec.decode(data: "bc1qtest|bitcoin".hs.data, type: .btcAddress) == nil)
    }

    // MARK: Monero

    @Test func takesMoneroHeightFromAccountData() throws {
        let result = try decoded("4addr|viewkey|3200000".hs.data, .moneroWatchAccount)

        guard case let .moneroWatchAccount(address, viewKey) = result.accountType else {
            Issue.record("not a monero watch account")
            return
        }

        #expect(address == "4addr")
        #expect(viewKey == "viewkey")
        #expect(result.restoreSettings[.monero]?.birthdayHeight == 3_200_000)
    }

    @Test func leavesHeightToWalletSettingsWhenDataHasTwoParts() throws {
        let result = try decoded("4addr|viewkey".hs.data, .moneroWatchAccount)
        #expect(result.restoreSettings.isEmpty)
    }

    @Test func threePartDataAlwaysWinsOverWalletSettings() throws {
        // the account data is authenticated, the plain-text wallet settings are not
        for string in ["4addr|viewkey|-1", "4addr|viewkey|abc", "4addr|viewkey|0", "4addr|viewkey|999999999999"] {
            let result = try decoded(string.hs.data, .moneroWatchAccount)
            #expect(result.restoreSettings[.monero]?.birthdayHeight == 0, "unusable height in \(string) must land as 0")
        }

        #expect(AccountTypeBackupCodec.decode(data: "4addr|viewkey|1|2".hs.data, type: .moneroWatchAccount) == nil)
    }

    @Test func writesMoneroHeightForAndroid() {
        let accountType = AccountType.moneroWatchAccount(address: "4addr", viewKey: "viewkey")
        let data = AccountTypeBackupCodec.data(accountType: accountType, watchHeight: 3_200_000)

        #expect(String(decoding: data, as: UTF8.self) == "4addr|viewkey|3200000")
    }

    // MARK: Zcash

    @Test func takesZcashHeightFromAccountData() throws {
        let result = try decoded("\(ZcashViewingKeyAccountTests.ufvk)|3002501".hs.data, .zcashViewingKey)

        #expect(result.accountType == .zcashViewingKey(ufvk: ZcashViewingKeyAccountTests.ufvk))
        #expect(result.restoreSettings[.zcash]?.birthdayHeight == 3_002_501)
    }

    @Test func unusableZcashHeightLandsAsZero() throws {
        for height in ["-1", "abc", "", "999999999999"] {
            let result = try decoded("\(ZcashViewingKeyAccountTests.ufvk)|\(height)".hs.data, .zcashViewingKey)
            #expect(result.restoreSettings[.zcash]?.birthdayHeight == 0, "unusable height \(height) must land as 0")
        }
    }

    @Test func zcashHeightBoundsMatchMonero() throws {
        let ufvk = ZcashViewingKeyAccountTests.ufvk
        for (height, expected) in [("0", 0), ("100000000", 100_000_000), ("100000001", 0), (" 3002501", 0)] {
            let result = try decoded("\(ufvk)|\(height)".hs.data, .zcashViewingKey)
            #expect(result.restoreSettings[.zcash]?.birthdayHeight == expected, "height \(height)")
        }
    }

    @Test func zcashRoundTrips() throws {
        let accountType = AccountType.zcashViewingKey(ufvk: ZcashViewingKeyAccountTests.ufvk)
        let result = try decoded(AccountTypeBackupCodec.data(accountType: accountType, watchHeight: 3_002_501), .zcashViewingKey)

        #expect(result.accountType == accountType)
        #expect(result.restoreSettings[.zcash]?.birthdayHeight == 3_002_501)
    }

    @Test func rejectsZcashDataWithoutAValidKey() {
        let ufvk = ZcashViewingKeyAccountTests.ufvk
        for string in [ufvk, "\(ufvk)|1|2", "|3002501", "garbage|3002501", "\(ufvk.dropLast())|3002501"] {
            #expect(AccountTypeBackupCodec.decode(data: string.hs.data, type: .zcashViewingKey) == nil, "\(string.prefix(24)) was accepted")
        }
    }

    @Test func writesZcashHeightForAndroid() {
        let accountType = AccountType.zcashViewingKey(ufvk: ZcashViewingKeyAccountTests.ufvk)
        let data = AccountTypeBackupCodec.data(accountType: accountType, watchHeight: 3_002_501)

        #expect(String(decoding: data, as: UTF8.self) == "\(ZcashViewingKeyAccountTests.ufvk)|3002501")
    }

    // MARK: XRP, Tron, mnemonic

    @Test func normalizesXrpXAddress() throws {
        let classic = "rG1QQv2nh2gr7RCZ1P8YYcBUKCCN633jCn"
        let xAddress = "XVMEz67QftZamMQtmWCaW2urrZFhrT5UUETXFsPhSPzWPRY" // same account, no tag

        guard case let .xrpAddress(address) = try decoded(xAddress.hs.data, .xrpAddress).accountType else {
            Issue.record("not an xrp address")
            return
        }

        #expect(address == classic)

        guard case let .xrpAddress(plain) = try decoded(classic.hs.data, .xrpAddress).accountType else {
            Issue.record("not an xrp address")
            return
        }

        #expect(plain == classic)
    }

    @Test func writesTronInBase58AndReadsBothForms() throws {
        let base58 = "TQn9Y2khEsLJW1ChVWFMSMeRDow5KcbLSE"
        let accountType = try #require(AccountTypeBackupCodec.decode(data: base58.hs.data, type: .tronAddress)?.accountType)

        guard case let .tronAddress(address) = accountType else {
            Issue.record("not a tron address")
            return
        }

        #expect(String(decoding: AccountTypeBackupCodec.data(accountType: accountType, watchHeight: 0), as: UTF8.self) == base58)

        // the hex form iOS wrote until this change
        guard case let .tronAddress(fromHex) = try decoded(address.hex.hs.data, .tronAddress).accountType else {
            Issue.record("not a tron address")
            return
        }

        #expect(fromHex.base58 == base58)
    }

    /// Android stores the address as typed; it comes back in the kit's lowercase form, and anything
    /// that is not an address of that chain skips the account
    @Test func readsThorAndMayaAddressesInCanonicalForm() throws {
        let thor = "thor1le9eykyndunax8k24w8fykd8ndx35w2h27c008"
        let maya = "maya1le9eykyndunax8k24w8fykd8ndx35w2h2fxreh"

        #expect(try decoded(thor.uppercased().hs.data, .thorChainAddress).accountType == .thorChainAddress(address: thor))
        #expect(try decoded(maya.hs.data, .mayaChainAddress).accountType == .mayaChainAddress(address: maya))
        #expect(String(decoding: AccountTypeBackupCodec.data(accountType: .thorChainAddress(address: thor), watchHeight: 0), as: UTF8.self) == thor)

        #expect(AccountTypeBackupCodec.decode(data: maya.hs.data, type: .thorChainAddress) == nil)
        #expect(AccountTypeBackupCodec.decode(data: thor.hs.data, type: .mayaChainAddress) == nil)
        #expect(AccountTypeBackupCodec.decode(data: "garbage".hs.data, type: .thorChainAddress) == nil)
    }

    /// Android writes the account id as UTF-8, implicit (64 hex) and named alike
    @Test func roundTripsNearImplicitAndNamedAccounts() throws {
        let implicit = "98793cd91a3f870fb126f66285808c7e094afcfc4eda8a970f6648cdf0dbd6de"
        let named = "alice.near"

        for address in [implicit, named] {
            let accountType = AccountType.nearAddress(address: address)
            let data = AccountTypeBackupCodec.data(accountType: accountType, watchHeight: 0)

            #expect(String(decoding: data, as: UTF8.self) == address)
            #expect(try decoded(data, .nearAddress).accountType == accountType)
        }
    }

    // MARK: secrets

    /// The exported secret gives the plaintext and the id of the backups written from `AccountType` before.
    @Test func writesSecretsAsBefore() throws {
        let key = Data(repeating: 0x8F, count: 32)
        let xprv = try HDExtendedKey(extendedKey: "xprv9s21ZrQH143K3GJpoapnV8SFfukcVBSfeCficPSGfubmSFDxo1kuHnLisriDvSnRRuL2Qrg5ggqHKNVpxR86QEC8w35uxmGoggxtQTPvfUu")

        let vectors: [(AccountType, Data)] = [
            (.mnemonic(words: ["first", "second"], salt: "", bip39Compliant: true), "first second".hs.data),
            (.mnemonic(words: ["first", "second"], salt: "s@lt", bip39Compliant: true), "first second@s@lt".hs.data),
            (.mnemonic(words: ["first", "second"], salt: "salt", bip39Compliant: false), "first second&nonBip39Compliant@salt".hs.data),
            (.moneroMnemonic(words: ["first", "second"], passphrase: ""), "first second".hs.data),
            (.moneroMnemonic(words: ["first", "second"], passphrase: "offset"), "first second@offset".hs.data),
            (.evmPrivateKey(data: key), key),
            (.trcPrivateKey(data: key), key),
            (.stellarSecretKey(secretSeed: "SECRET"), "SECRET".hs.data),
            (.hdExtendedKey(key: xprv), xprv.serialized),
        ]

        for (accountType, plaintext) in vectors {
            let secret = try #require(AccountSecret(accountType: accountType))

            #expect(AccountTypeBackupCodec.data(secret: secret) == plaintext)
            #expect(accountType.uniqueId(hashed: false) == plaintext)
            #expect(secret.uniqueId == Data(SHA512.hash(data: plaintext)))
            #expect(secret.uniqueId == accountType.uniqueId())
        }
    }

    // MARK: other types

    @Test func writesPlainStringTypesAsIs() {
        let ton = AccountType.tonAddress(address: "UQtest")
        #expect(String(decoding: AccountTypeBackupCodec.data(accountType: ton, watchHeight: 0), as: UTF8.self) == "UQtest")

        let stellar = AccountType.stellarAccount(accountId: "GTEST")
        #expect(String(decoding: AccountTypeBackupCodec.data(accountType: stellar, watchHeight: 0), as: UTF8.self) == "GTEST")
    }

    // MARK: mnemonic validation

    @Test func readsValidMnemonic() throws {
        let words = Array(repeating: "abandon", count: 11) + ["about"]
        let data = "\(words.joined(separator: " "))@salt".hs.data

        #expect(try decoded(data, .mnemonic).accountType == .mnemonic(words: words, salt: "salt", bip39Compliant: true))
    }

    @Test func rejectsMnemonicWithBadChecksum() {
        let data = (Array(repeating: "abandon", count: 12).joined(separator: " ") + "@").hs.data

        #expect(AccountTypeBackupCodec.decode(data: data, type: .mnemonic) == nil)
        let error = #expect(throws: AppError.self) {
            try AccountTypeBackupCodec.validatedDecode(data: data, type: .mnemonic)
        }
        guard case .wordsChecksum? = error else {
            Issue.record("not the checksum error")
            return
        }
    }

    @Test func rejectsMnemonicWithWrongWordCount() {
        let data = (Array(repeating: "abandon", count: 11).joined(separator: " ") + "@").hs.data

        #expect(AccountTypeBackupCodec.decode(data: data, type: .mnemonic) == nil)
        let error = #expect(throws: AppError.self) {
            try AccountTypeBackupCodec.validatedDecode(data: data, type: .mnemonic)
        }
        guard case .invalidWords(count: 11)? = error else {
            Issue.record("not the word count error")
            return
        }
    }

    /// The words are stored joined by commas, so a word with one would be read back as two.
    @Test func rejectsNonCompliantMnemonicWithACommaInAWord() throws {
        func data(_ words: [String]) -> Data {
            AccountTypeBackupCodec.data(secret: .mnemonic(words: words, salt: "salt", bip39Compliant: false))
        }

        let error = #expect(throws: AppError.self) {
            try AccountTypeBackupCodec.validatedDecode(data: data(["first", "sec,ond", "third"]), type: .mnemonic)
        }
        guard case .wordsChecksum? = error else {
            Issue.record("not the checksum error")
            return
        }

        let words = ["first", "second", "third"]
        #expect(try decoded(data(words), .mnemonic).accountType == .mnemonic(words: words, salt: "salt", bip39Compliant: false))
    }

    /// As above: 25 words with a comma in one would be read back as 26.
    @Test func rejectsMoneroMnemonicWithACommaInAWord() throws {
        let words = (1 ... 25).map { "word\($0)" }
        let wordsWithComma: [String] = words.dropLast() + ["wo,rd"]

        for passphrase in ["", "offset"] {
            let data = AccountTypeBackupCodec.data(secret: .moneroMnemonic(words: wordsWithComma, passphrase: passphrase))
            let error = #expect(throws: AppError.self) {
                try AccountTypeBackupCodec.validatedDecode(data: data, type: .moneroMnemonic)
            }
            guard case .wordsChecksum? = error else {
                Issue.record("not the checksum error")
                return
            }

            let accountType = AccountType.moneroMnemonic(words: words, passphrase: passphrase)
            #expect(try decoded(AccountTypeBackupCodec.data(secret: .moneroMnemonic(words: words, passphrase: passphrase)), .moneroMnemonic).accountType == accountType)
        }
    }

    @Test func skipsPasskey() {
        #expect(AccountTypeBackupCodec.decode(data: Data(repeating: 1, count: 16), type: .passkeyOwned) == nil)
    }

    // MARK: helpers

    private func decoded(_ data: Data, _ type: AccountType.Abstract) throws -> AccountTypeBackupCodec.Decoded {
        try #require(AccountTypeBackupCodec.decode(data: data, type: type))
    }

    private func decodeAbstract(_ name: String) throws -> AccountType.Abstract {
        try JSONDecoder().decode(AccountType.Abstract.self, from: Data("\"\(name)\"".utf8))
    }
}
