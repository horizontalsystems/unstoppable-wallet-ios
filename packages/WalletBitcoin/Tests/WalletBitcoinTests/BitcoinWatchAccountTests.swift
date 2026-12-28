import BitcoinCore
import Foundation
import HdWalletKit
import MarketKit
import Testing
@testable import WalletBitcoin
import WalletCore

/// The account rules the Bitcoin plugin took over from `WatchViewModel` and `AccountType.supports(token:)`.
struct BitcoinWatchAccountTests {
    private let plugin = BitcoinPlugin()

    @Test(arguments: [
        (BlockchainType.bitcoin, TokenType.derived(derivation: .bip84), ScriptType.p2wpkh),
        (.litecoin, .derived(derivation: .bip49), .p2sh),
        (.bitcoinCash, .addressType(type: .type145), .p2pkh),
        (.ecash, .addressType(type: .type145), .p2pkh),
        (.dash, .native, .p2sh),
    ])
    func watchAccountKeepsParsedTokenType(blockchainType: BlockchainType, tokenType: TokenType, scriptType: ScriptType) throws {
        let address = BitcoinAddress(raw: "raw-address", blockchainType: blockchainType, tokenType: tokenType, scriptType: scriptType)
        let accountType = try #require(try plugin.watchAccountType(address: address))

        guard case let .btcAddress(raw, type, token) = accountType else {
            Issue.record("Expected a Bitcoin watch account")
            return
        }

        #expect(raw == "raw-address")
        #expect(type == blockchainType)
        #expect(token == tokenType)
    }

    @Test(arguments: [BlockchainType.bitcoinCash, .ecash])
    func scriptHashAddressIsRefused(blockchainType: BlockchainType) {
        let address = BitcoinAddress(raw: "raw-address", blockchainType: blockchainType, tokenType: .addressType(type: .type145), scriptType: .p2sh)

        #expect(throws: (any Error).self) { try plugin.watchAccountType(address: address) }
    }

    @Test func mnemonicSupportsOwnTokenTypes() {
        let mnemonic = AccountType.mnemonic(words: [], salt: "", bip39Compliant: true)

        #expect(plugin.supports(accountType: mnemonic, token: token(.bitcoin, .derived(derivation: .bip86))) == true)
        #expect(plugin.supports(accountType: mnemonic, token: token(.bitcoinCash, .addressType(type: .type0))) == true)
        #expect(plugin.supports(accountType: mnemonic, token: token(.dash, .native)) == true)
        #expect(plugin.supports(accountType: mnemonic, token: token(.bitcoin, .native)) == false)
        #expect(plugin.supports(accountType: mnemonic, token: token(.ethereum, .native)) == nil)
    }

    @Test func extendedKeySupportsItsPurposeAndCoin() throws {
        let zpub = "zpub6rFR7y4Q2AijBEqTUquhVz398htDFrtymD9xYYfG1m4wAcvPhXNfE3EfH1r1ADqtfSdVCToUG868RvUUkgDKf31mGDtKsAYz2oz2AGutZYs"
        let accountType = try AccountType.hdExtendedKey(key: HDExtendedKey(extendedKey: zpub))

        #expect(plugin.supports(accountType: accountType, token: token(.bitcoin, .derived(derivation: .bip84))) == true)
        #expect(plugin.supports(accountType: accountType, token: token(.bitcoin, .derived(derivation: .bip44))) == false)
        #expect(plugin.supports(accountType: accountType, token: token(.dash, .native)) == false)
    }

    @Test func watchedAddressSupportsItsOwnTokenOnly() {
        let accountType = AccountType.btcAddress(address: "raw-address", blockchainType: .bitcoin, tokenType: .derived(derivation: .bip84))

        #expect(plugin.supports(accountType: accountType, token: token(.bitcoin, .derived(derivation: .bip84))) == true)
        #expect(plugin.supports(accountType: accountType, token: token(.bitcoin, .derived(derivation: .bip49))) == false)
        #expect(plugin.supports(accountType: accountType, token: token(.litecoin, .derived(derivation: .bip84))) == false)
    }

    /// nil leaves the answer to the host's `AccountTokenSupport`.
    @Test func passkeyAccountIsLeftToHost() {
        let passkey = AccountType.passkeyOwned(credentialID: Data(repeating: 4, count: 16))

        #expect(plugin.supports(accountType: passkey, token: token(.bitcoin, .derived(derivation: .bip84))) == nil)
    }

    private func token(_ blockchainType: BlockchainType, _ tokenType: TokenType) -> Token {
        Token(
            coin: Coin(uid: "coin", name: "Coin", code: "COIN"),
            blockchain: Blockchain(type: blockchainType, name: blockchainType.uid, explorerUrl: nil),
            type: tokenType,
            decimals: 8
        )
    }
}
