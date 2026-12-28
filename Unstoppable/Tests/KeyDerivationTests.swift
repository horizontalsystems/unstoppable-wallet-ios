import EvmKit
import Foundation
import HdWalletKit
import Testing
@testable import WalletCore

/// Pins the key derivation behind the Private Keys / Public Keys screens. Vectors: BIP32/BIP44/BIP84 for the
/// "abandon ... about" mnemonic, the Ethereum m/44'/60'/0'/0/0 key for the same mnemonic, and SEP-0005 test case 1.
struct KeyDerivationTests {
    private static let mnemonic = AccountType.mnemonic(words: Array(repeating: "abandon", count: 11) + ["about"], salt: "", bip39Compliant: true)

    private static let bip32RootKey = "xprv9s21ZrQH143K3GJpoapnV8SFfukcVBSfeCficPSGfubmSFDxo1kuHnLisriDvSnRRuL2Qrg5ggqHKNVpxR86QEC8w35uxmGoggxtQTPvfUu"
    private static let bip84AccountPublicKey = "zpub6rFR7y4Q2AijBEqTUquhVz398htDFrtymD9xYYfG1m4wAcvPhXNfE3EfH1r1ADqtfSdVCToUG868RvUUkgDKf31mGDtKsAYz2oz2AGutZYs"
    private static let bip44AccountPublicKey = "xpub6BosfCnifzxcFwrSzQiqu2DBVTshkCXacvNsWGYJVVhhawA7d4R5WSWGFNbi8Aw6ZRc1brxMyWMzG3DSSSSoekkudhUd9yLb6qx39T9nMdj"
    private static let bip44AccountPrivateKey = "xprv9xpXFhFpqdQK3TmytPBqXtGSwS3DLjojFhTGht8gwAAii8py5X6pxeBnQ6ehJiyJ6nDjWGJfZ95WxByFXVkDxHXrqu53WCRGypk2ttuqncb"

    // MARK: BitcoinExtendedKeyService

    @Test func bip32RootKey() {
        let service = BitcoinExtendedKeyService(mode: .bip32RootKey, accountType: Self.mnemonic)

        #expect(service.key == Self.bip32RootKey)
        #expect(service.blockchain == nil)
        #expect(service.account == nil)
        #expect(service.keyIsPrivate)
    }

    @Test func bip84AccountExtendedPublicKey() {
        let service = BitcoinExtendedKeyService(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)
        service.set(derivation: .bip84)

        #expect(service.blockchain == .bitcoin)
        #expect(service.account == 0)
        #expect(service.key == Self.bip84AccountPublicKey)
        #expect(!service.keyIsPrivate)
    }

    @Test func bip44AccountExtendedPublicKey() {
        let service = BitcoinExtendedKeyService(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)

        #expect(service.derivation == .bip44)
        #expect(service.blockchain == .bitcoin)
        #expect(service.account == 0)
        #expect(service.key == Self.bip44AccountPublicKey)
    }

    @Test func bip44AccountExtendedPrivateKey() {
        let service = BitcoinExtendedKeyService(mode: .accountExtendedPrivateKey, accountType: Self.mnemonic)

        #expect(service.key == Self.bip44AccountPrivateKey)
        #expect(service.keyIsPrivate)
    }

    @Test func accountChangesKey() {
        let service = BitcoinExtendedKeyService(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)

        service.set(account: 1)
        #expect(service.account == 1)
        #expect(service.key != nil)
        #expect(service.key != Self.bip44AccountPublicKey)

        service.set(account: 0)
        #expect(service.key == Self.bip44AccountPublicKey)
    }

    @Test func supportedBlockchainsFollowDerivation() {
        let service = BitcoinExtendedKeyService(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)
        #expect(service.supportedBlockchains == [.bitcoin, .bitcoinCash, .litecoin, .dash])

        service.set(derivation: .bip84)
        #expect(service.supportedBlockchains == [.bitcoin, .litecoin])
    }

    @Test func unsupportedBlockchainFallsBackOnDerivationChange() {
        let service = BitcoinExtendedKeyService(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)

        service.set(blockchain: .dash)
        #expect(service.blockchain == .dash)

        service.set(derivation: .bip84)
        #expect(service.blockchain == .bitcoin)
    }

    @Test func derivationSwitchableOnlyForMnemonic() throws {
        #expect(BitcoinExtendedKeyService(mode: .accountExtendedPublicKey, accountType: Self.mnemonic).derivationSwitchable)

        let key = try HDExtendedKey(extendedKey: Self.bip84AccountPublicKey)
        let service = BitcoinExtendedKeyService(mode: .accountExtendedPublicKey, accountType: .hdExtendedKey(key: key))

        #expect(!service.derivationSwitchable)
        #expect(service.derivation == .bip84)
        #expect(service.blockchain == nil)
        #expect(service.account == nil)
        #expect(service.key == Self.bip84AccountPublicKey)
    }

    // MARK: SecretKeyKind

    @Test func evmPrivateKeyFromMnemonic() {
        #expect(SecretKeyKind.evmPrivateKey.key(accountType: Self.mnemonic, evmChain: .ethereum) == "1ab42cc412b618bdea3a599e3c9bae199ebf030895b039e9db1e30dafb12b727")
    }

    @Test func rawPrivateKeysAreHexEncoded() {
        let data = Data((0 ..< 32).map { UInt8($0) })
        let hex = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"

        #expect(SecretKeyKind.evmPrivateKey.key(accountType: .evmPrivateKey(data: data)) == hex)
        #expect(SecretKeyKind.tronPrivateKey.key(accountType: .trcPrivateKey(data: data)) == hex)
    }

    @Test func unsupportedAccountTypesHaveNoSecretKey() throws {
        let evmAddress = AccountType.evmAddress(address: .init(raw: Data(repeating: 1, count: 20)))
        let hdExtendedKey = try AccountType.hdExtendedKey(key: HDExtendedKey(extendedKey: Self.bip84AccountPublicKey))

        for kind in [SecretKeyKind.evmPrivateKey, .tronPrivateKey] {
            #expect(kind.key(accountType: evmAddress) == nil)
            #expect(kind.key(accountType: hdExtendedKey) == nil)
        }
    }
}
