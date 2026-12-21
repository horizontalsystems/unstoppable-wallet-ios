import Foundation
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

/// The keys of Zcash view-only accounts (Android `AccountType.ZcashViewingKey`): which viewing keys the app accepts and
/// what a seed derives. The account type and its screens are pinned by the app's `ZcashViewingKeyAccountTests`.
struct ZcashViewingKeyTests {
    // MARK: keys

    @Test func watchAddressIsTheKeysDefaultSaplingAddress() throws {
        // shown and copied as the wallet's address: the key's default Sapling address, never the key
        let address = try #require(ZcashPlugin().watchAddress(accountType: .zcashViewingKey(ufvk: Self.ufvk)))
        let tool = DerivationTool(networkType: .mainnet)
        #expect(try address == (tool.saplingReceiver(from: tool.deriveUnifiedAddressFrom(ufvk: Self.ufvk)).stringEncoded))
        #expect(address.hasPrefix("zs1"))
        #expect(address != Self.ufvk)
        #expect(ZcashPlugin().watchAddress(accountType: .moneroWatchAccount(address: "4addr", viewKey: "key")) == nil)
    }

    @Test func acceptsOnlyUnifiedFullViewingKeys() {
        let tool = DerivationTool(networkType: .mainnet)

        #expect(tool.isValidUnifiedFullViewingKey(Self.ufvk))
        #expect(!tool.isValidUnifiedFullViewingKey(String(Self.ufvk.dropLast())))
        #expect(!tool.isValidUnifiedFullViewingKey("u1qpatys4zruk99pg59gcscrt7y6akvl9vrhcfyhm9yxvxz7h87q6n8cgrzzpe9zru68uq39uhmlpp5uefxu0su5uqyqfe5zp3tycn0ecl"))
        #expect(!tool.isValidUnifiedFullViewingKey("xpub661MyMwAqRbcFtXgS5sYJABqqG9YLmC4Q1Rdap9gSE8NqtwybGhePY2gZ29ESFjqJoCu1Rupje8YtGqsefD265TMg7usUDFdp6W1EGMcet8"))
    }

    @Test func appAcceptsOnlyMainnetUnifiedFullViewingKeys() throws {
        let testnetTool = DerivationTool(networkType: .testnet)
        let testnetKey = try testnetTool.deriveUnifiedFullViewingKey(from: testnetTool.deriveUnifiedSpendingKey(seed: Self.seed, accountIndex: .zero)).stringEncoded

        #expect(ZcashAdapter.isValidViewingKey(Self.ufvk))
        #expect(!ZcashAdapter.isValidViewingKey(String(Self.ufvk.dropLast())))
        // trimming is the caller's job: the Watch screen trims before it asks
        #expect(!ZcashAdapter.isValidViewingKey(" \(Self.ufvk)\n"))
        #expect(!ZcashAdapter.isValidViewingKey(testnetKey))
        #expect(!ZcashAdapter.isValidViewingKey("xpub661MyMwAqRbcFtXgS5sYJABqqG9YLmC4Q1Rdap9gSE8NqtwybGhePY2gZ29ESFjqJoCu1Rupje8YtGqsefD265TMg7usUDFdp6W1EGMcet8"))
    }

    @Test func seedDerivesAPinnedViewingKey() throws {
        // pinned so a change in derivation shows up; TODO: confirm it against Android's Public Keys for the same phrase
        let mnemonic = AccountType.mnemonic(words: Self.words, salt: "", bip39Compliant: true)
        #expect(try #require(ZcashAdapter.unifiedFullViewingKey(accountType: mnemonic)) == Self.abandonUfvk)

        let withPassphrase = AccountType.mnemonic(words: Self.words, salt: "passphrase", bip39Compliant: true)
        #expect(ZcashAdapter.unifiedFullViewingKey(accountType: withPassphrase) != Self.abandonUfvk)
    }

    @Test func uppercaseKeyOpensTheSameAccount() {
        // bech32m allows an all-uppercase string, as a QR code encodes it, and from SDK 9.0.0 the SDK accepts one
        // and keeps its text as given. The account is identified by that text: stored as typed, one key would be
        // two accounts
        #expect(ZcashAdapter.normalizedViewingKey(Self.ufvk.uppercased(), networkType: .mainnet) == Self.ufvk)
        #expect(ZcashAdapter.normalizedViewingKey(Self.ufvk, networkType: .mainnet) == Self.ufvk)
    }

    @Test func aKeyThatIsNotValidIsNotNormalized() {
        #expect(ZcashAdapter.normalizedViewingKey("zxviews1notakey", networkType: .mainnet) == nil)
        // mixed case is no bech32m string
        let mixed = Self.ufvk.prefix(20).uppercased() + Self.ufvk.dropFirst(20)
        #expect(ZcashAdapter.normalizedViewingKey(mixed, networkType: .mainnet) == nil)
    }

    @Test func rejectsTestnetKeyOnMainnet() throws {
        let tool = DerivationTool(networkType: .testnet)
        let spendingKey = try tool.deriveUnifiedSpendingKey(seed: Self.seed, accountIndex: .zero)
        let testnetKey = try tool.deriveUnifiedFullViewingKey(from: spendingKey).stringEncoded

        #expect(testnetKey.hasPrefix("uviewtest1"))
        #expect(!DerivationTool(networkType: .mainnet).isValidUnifiedFullViewingKey(testnetKey))
    }

    @Test func viewingKeyComesAsIsAndSeedDerivesAccountZero() throws {
        #expect(ZcashAdapter.unifiedFullViewingKey(accountType: .zcashViewingKey(ufvk: Self.ufvk)) == Self.ufvk)

        let mnemonic = AccountType.mnemonic(words: Self.words, salt: "", bip39Compliant: true)
        let derived = try #require(ZcashAdapter.unifiedFullViewingKey(accountType: mnemonic))

        #expect(derived.hasPrefix(ZcashAdapter.networkType == .mainnet ? "uview1" : "uviewtest1"))
        #expect(DerivationTool(networkType: ZcashAdapter.networkType).isValidUnifiedFullViewingKey(derived))
        #expect(ZcashAdapter.unifiedFullViewingKey(accountType: mnemonic) == derived)

        #expect(ZcashAdapter.unifiedFullViewingKey(accountType: .moneroWatchAccount(address: "4addr", viewKey: "key")) == nil)
    }

    @Test func seedKeyKeepsTransparentAddress() throws {
        let mnemonic = AccountType.mnemonic(words: Self.words, salt: "", bip39Compliant: true)
        let derived = try #require(ZcashAdapter.unifiedFullViewingKey(accountType: mnemonic))

        #expect(ZcashAdapter.hasTransparentAddress(accountType: mnemonic))
        #expect(ZcashAdapter.hasTransparentAddress(accountType: .zcashViewingKey(ufvk: derived)))
        #expect(!ZcashAdapter.hasTransparentAddress(accountType: .zcashViewingKey(ufvk: "garbage")))
    }
}

extension ZcashViewingKeyTests {
    /// the zcashnames.com registry key, a public mainnet UFVK
    static let ufvk = ZnsResolver.mainnetViewingKey

    /// ZIP-32 account 0 of `words` on mainnet
    private static let abandonUfvk = "uview1qggz6nejagvka9wtm9r7xf84kkwy4cc0cgchptr98w0cyz33cj4958q5ulkd32nz2u3s0sp9yhcw7tu2n3nlw9x6ulghyd2zgc857tnzme2zpr3vn24zhtm2rjduv9a5zxlmzz404n7l0k69gmu4tfn2g3vpcn03rhz63e3l92fn8gra37tyly7utvgveswl20vz23pu84rc2nyqess38wvlgr2xzyhgj232ne5qutpe6ql6ghzetdy7pfzcmdzd5gd5dnwk25fwv7nnzmnty7u5ax3nzzgr6pdc905ckpd0s9v2cvn7e03qm7r46e5ngax536ywz7zxjptymm90px0rhvmqtwvttuy6d7degly023lqvskclk6mezyt69dwu6c4tfzrjgq4uuh5xa9m5dclgatykgtrrw268qe5pldfkx73f2kd5yyy2tjpjql92pa6tsk2nh2h88q23nee9z379het4akl6haqmuwf9d0nl0susg4tnxyk"

    /// BIP-39 test vector, all-zero entropy
    private static let words = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about".components(separatedBy: " ")

    private static var seed: [UInt8] {
        [UInt8](AccountType.mnemonic(words: words, salt: "", bip39Compliant: true).mnemonicSeed ?? Data())
    }
}
