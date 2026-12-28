import Foundation
import HdWalletKit
import MarketKit
import Testing
import WalletBitcoin
@testable import WalletCore

/// Zcash view-only accounts opened from a Unified Full Viewing Key (Android `AccountType.ZcashViewingKey`): the account
/// type and the app's screens, through the Zcash plugin the app registers. The key derivation is pinned by
/// WalletZcashTests' `ZcashViewingKeyTests`.
struct ZcashViewingKeyAccountTests {
    // MARK: account type

    @Test func viewingKeySeesOnlyNativeZec() {
        let type = AccountType.zcashViewingKey(ufvk: Self.ufvk)

        #expect(type.supports(token: Self.token(.zcash, .native)))
        #expect(!type.supports(token: Self.token(.ethereum, .native)))
        #expect(!type.supports(token: Self.token(.monero, .native)))
        #expect(BlockchainType.zcash.supports(accountType: type))
        #expect(!BlockchainType.bitcoin.supports(accountType: type))
    }

    @Test func viewingKeyIsAWatchAccount() throws {
        let account = WalletCore.Account(id: "id", level: 0, name: "Zcash", type: .zcashViewingKey(ufvk: Self.ufvk), origin: .restored, backedUp: true, fileBackedUp: false)

        #expect(account.watchAccount)
        // shown and copied as the wallet's address: the key's default Sapling address, never the key
        // (the exact derivation is pinned by WalletZcashTests' `ZcashViewingKeyTests.watchAddressIsTheKeysDefaultSaplingAddress`)
        let address = try #require(account.type.watchAddress)
        #expect(address.hasPrefix("zs1"))
        #expect(address != Self.ufvk)
        #expect(account.type.detailedDescription == "balance.watch_wallet.typed".localized("Zcash"))
        #expect(account.type.watchBirthdayBlockchainType == .zcash)
        #expect(account.type.description == "Zcash Viewing Key")
    }

    @Test func sameKeyIsOneAccount() {
        let type = AccountType.zcashViewingKey(ufvk: Self.ufvk)

        #expect(type == .zcashViewingKey(ufvk: Self.ufvk))
        #expect(type.uniqueId() == AccountType.zcashViewingKey(ufvk: Self.ufvk).uniqueId())
        #expect(type != .zcashViewingKey(ufvk: Self.ufvk + "x"))
        #expect(type.hashValue == AccountType.zcashViewingKey(ufvk: Self.ufvk).hashValue)
    }

    // MARK: keys

    @Test func viewingKeySeesNoZcashToken() {
        let type = AccountType.zcashViewingKey(ufvk: Self.ufvk)
        #expect(!type.supports(token: Self.token(.zcash, .eip20(address: "0x0"))))
    }

    @Test func publicKeysHideViewingKeyFromOtherKeyTypes() throws {
        let xpub = try HDExtendedKey(extendedKey: "xpub661MyMwAqRbcFtXgS5sYJABqqG9YLmC4Q1Rdap9gSE8NqtwybGhePY2gZ29ESFjqJoCu1Rupje8YtGqsefD265TMg7usUDFdp6W1EGMcet8")
        let types: [AccountType] = [
            .passkeyOwned(credentialID: Data(repeating: 4, count: 16)),
            .evmPrivateKey(data: Data(repeating: 2, count: 32)),
            .trcPrivateKey(data: Data(repeating: 3, count: 32)),
            .hdExtendedKey(key: xpub),
        ]

        for type in types {
            #expect(!PublicKeysViewModel(account: Self.account(type)).showZcashViewingKey, "\(type.description) shows a Zcash viewing key")
        }
    }

    @Test func onlyMoneroAndZcashWatchAccountsAskForBirthday() {
        #expect(AccountType.moneroWatchAccount(address: "4addr", viewKey: "key").watchBirthdayBlockchainType == .monero)
        #expect(AccountType.zcashViewingKey(ufvk: Self.ufvk).watchBirthdayBlockchainType == .zcash)
        #expect(AccountType.mnemonic(words: Self.words, salt: "", bip39Compliant: true).watchBirthdayBlockchainType == nil)
        #expect(AccountType.tonAddress(address: "UQ...").watchBirthdayBlockchainType == nil)
    }

    @Test func publicKeysShowViewingKeyForSeedAndViewingKeyOnly() {
        let viewingKey = PublicKeysViewModel(account: Self.account(.zcashViewingKey(ufvk: Self.ufvk)))
        #expect(viewingKey.showZcashViewingKey)
        #expect(!viewingKey.showEvmAddress)
        #expect(!viewingKey.showTronAddress)
        #expect(BitcoinPlugin().extendedKeyModes(accountType: .zcashViewingKey(ufvk: Self.ufvk)).isEmpty)
        #expect(viewingKey.pluginItems.isEmpty)
        #expect(viewingKey.endPluginItems.isEmpty)

        #expect(PublicKeysViewModel(account: Self.account(.mnemonic(words: Self.words, salt: "", bip39Compliant: true))).showZcashViewingKey)
        #expect(!PublicKeysViewModel(account: Self.account(.moneroWatchAccount(address: "4addr", viewKey: "key"))).showZcashViewingKey)
        #expect(!PublicKeysViewModel(account: Self.account(.tonAddress(address: "UQ..."))).showZcashViewingKey)
    }
}

extension ZcashViewingKeyAccountTests {
    /// the zcashnames.com registry key, a public mainnet UFVK (`ZnsResolver.mainnetViewingKey` in WalletZcash)
    static let ufvk = "uview1209ld9y4fr2sel9q87kfjg7xm2sy53e3qf7dvcw3w8jwhhjpldl8z0vk0a6hveg4jk7xcn0rc9mr8yg77djfpc0uxrm5pqzt8q7ul4w0nvs3x5q9vmk9nm2crywtqaealek4mp47ur7ywu7g4g4xcdlwv6gnqzvu5panv5je2ps6rxmx4856unlt5wde8fpz8uhrqchmwhn2j252h3cyx5phad877xezerm6ex8l5kcfjw02ll7m0nspfufamh3ae9ea48395elptspnv6vvc70j2gcjrdze9syt8kpr2kc67flvg8687thdkpha7lpt9r4p9wjty90q2v2yjanqsr2zrecrqs7lfx9cpkmshf7jyh2vvwfqnyzwtpuy7p72hm2mjhperdafvm9u5rwa6s6urcy0uw30f687e3jnmas45qfqtwyz39kf6kxklfrdn7t4hkz56jegmlr8s8hwmt9wa8vz8zlmm76lrmzyj82nzpeqfu572njq"

    /// BIP-39 test vector, all-zero entropy
    private static let words = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about".components(separatedBy: " ")

    private static func account(_ type: AccountType) -> WalletCore.Account {
        WalletCore.Account(id: "id", level: 0, name: "Account", type: type, origin: .restored, backedUp: true, fileBackedUp: false)
    }

    private static func token(_ blockchainType: BlockchainType, _ type: TokenType) -> Token {
        Token(
            coin: Coin(uid: "coin", name: "Coin", code: "COIN"),
            blockchain: Blockchain(type: blockchainType, name: blockchainType.uid, explorerUrl: nil),
            type: type,
            decimals: 8
        )
    }
}

private extension PublicKeysViewModel {
    /// The viewing-key row `ZcashUI` adds at the end of Public Keys (`TestTags.publicKeysZcashViewingKey` in `Chains/Zcash`).
    var showZcashViewingKey: Bool {
        lastPluginItems.contains { $0.testTag == "public_keys_zcash_viewing_key" }
    }
}
