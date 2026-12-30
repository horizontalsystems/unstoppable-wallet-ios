import Foundation
import HdWalletKit
import Testing
@testable import WalletBitcoin
@testable import WalletCore

/// Pins the extended key derivation behind the Private Keys / Public Keys screens. Vectors: BIP32/BIP44/BIP84 for the
/// "abandon ... about" mnemonic.
@MainActor
struct KeyDerivationTests {
    private static let mnemonic = AccountType.mnemonic(words: Array(repeating: "abandon", count: 11) + ["about"], salt: "", bip39Compliant: true)

    private static let bip32RootKey = "xprv9s21ZrQH143K3GJpoapnV8SFfukcVBSfeCficPSGfubmSFDxo1kuHnLisriDvSnRRuL2Qrg5ggqHKNVpxR86QEC8w35uxmGoggxtQTPvfUu"
    private static let bip84AccountPublicKey = "zpub6rFR7y4Q2AijBEqTUquhVz398htDFrtymD9xYYfG1m4wAcvPhXNfE3EfH1r1ADqtfSdVCToUG868RvUUkgDKf31mGDtKsAYz2oz2AGutZYs"
    private static let bip44AccountPublicKey = "xpub6BosfCnifzxcFwrSzQiqu2DBVTshkCXacvNsWGYJVVhhawA7d4R5WSWGFNbi8Aw6ZRc1brxMyWMzG3DSSSSoekkudhUd9yLb6qx39T9nMdj"
    private static let bip44AccountPrivateKey = "xprv9xpXFhFpqdQK3TmytPBqXtGSwS3DLjojFhTGht8gwAAii8py5X6pxeBnQ6ehJiyJ6nDjWGJfZ95WxByFXVkDxHXrqu53WCRGypk2ttuqncb"

    @Test func bip32RootKey() async throws {
        let service = Self.service(mode: .bip32RootKey, accountType: Self.mnemonic)

        #expect(try await service.key() == Self.bip32RootKey)
        #expect(service.blockchain == nil)
        #expect(service.account == nil)
        #expect(service.keyIsPrivate)
    }

    @Test func bip84AccountExtendedPublicKey() async throws {
        let service = Self.service(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)
        service.set(derivation: .bip84)

        #expect(service.blockchain == .bitcoin)
        #expect(service.account == 0)
        #expect(try await service.key() == Self.bip84AccountPublicKey)
        #expect(!service.keyIsPrivate)
    }

    @Test func bip44AccountExtendedPublicKey() async throws {
        let service = Self.service(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)

        #expect(service.derivation == .bip44)
        #expect(service.blockchain == .bitcoin)
        #expect(service.account == 0)
        #expect(try await service.key() == Self.bip44AccountPublicKey)
    }

    @Test func bip44AccountExtendedPrivateKey() async throws {
        let service = Self.service(mode: .accountExtendedPrivateKey, accountType: Self.mnemonic)

        #expect(try await service.key() == Self.bip44AccountPrivateKey)
        #expect(service.keyIsPrivate)
    }

    @Test func accountChangesKey() async throws {
        let service = Self.service(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)

        service.set(account: 1)
        #expect(service.account == 1)
        #expect(try await service.key() != nil)
        #expect(try await service.key() != Self.bip44AccountPublicKey)
        #expect(try await service.key() == Self.derivedPublicKey(path: "m/44'/0'/1'"))

        service.set(account: 0)
        #expect(try await service.key() == Self.bip44AccountPublicKey)
    }

    @Test func supportedBlockchainsFollowDerivation() {
        let service = Self.service(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)
        #expect(service.supportedBlockchains == [.bitcoin, .bitcoinCash, .litecoin, .dash])

        service.set(derivation: .bip84)
        #expect(service.supportedBlockchains == [.bitcoin, .litecoin])
    }

    @Test func unsupportedBlockchainFallsBackOnDerivationChange() {
        let service = Self.service(mode: .accountExtendedPublicKey, accountType: Self.mnemonic)

        service.set(blockchain: .dash)
        #expect(service.blockchain == .dash)

        service.set(derivation: .bip84)
        #expect(service.blockchain == .bitcoin)
    }

    @Test func derivationSwitchableOnlyForMnemonic() async throws {
        #expect(Self.service(mode: .accountExtendedPublicKey, accountType: Self.mnemonic).derivationSwitchable)

        let key = try HDExtendedKey(extendedKey: Self.bip84AccountPublicKey)
        let service = Self.service(mode: .accountExtendedPublicKey, accountType: .hdExtendedKey(key: key))

        #expect(!service.derivationSwitchable)
        #expect(service.derivation == .bip84)
        #expect(service.blockchain == nil)
        #expect(service.account == nil)
        #expect(try await service.key() == Self.bip84AccountPublicKey)
    }

    /// A public key comes from the stored bytes of the account key, a private one from the exporter.
    @Test func importedKeysGiveTheKeysOfTheMnemonic() async throws {
        let master = try AccountType.hdExtendedKey(key: HDExtendedKey(extendedKey: Self.bip32RootKey))
        #expect(try await Self.service(mode: .bip32RootKey, accountType: master).key() == Self.bip32RootKey)
        #expect(try await Self.service(mode: .accountExtendedPrivateKey, accountType: master).key() == Self.bip44AccountPrivateKey)
        #expect(try await Self.service(mode: .accountExtendedPublicKey, accountType: master).key() == Self.bip44AccountPublicKey)

        let account = try AccountType.hdExtendedKey(key: HDExtendedKey(extendedKey: Self.bip44AccountPrivateKey))
        #expect(try await Self.service(mode: .accountExtendedPrivateKey, accountType: account).key() == Self.bip44AccountPrivateKey)
        #expect(try await Self.service(mode: .accountExtendedPublicKey, accountType: account).key() == Self.bip44AccountPublicKey)
    }
}

private extension KeyDerivationTests {
    /// The service with an exporter of the account's secret, and with the public keys in the form the app stores them.
    static func service(mode: BitcoinExtendedKeyMode, accountType: AccountType) -> BitcoinExtendedKeyService {
        let account = WalletCore.Account(id: "a", level: 0, name: "Test", type: accountType, origin: .restored, backedUp: true, fileBackedUp: false)

        return BitcoinExtendedKeyService(mode: mode, account: account, secretExporter: SecretExporter()) { key in
            let secret = try #require(AccountSecret(accountType: accountType))
            return try HDPublicKey(extendedKey: SoftwareKeyDeriver(secret: secret).publicKey(PublicKeyRequest(key: key, kind: .extendedPublicKey)))
        }
    }

    static func derivedPublicKey(path: String) throws -> String {
        let rootKey = try HDPrivateKey(seed: #require(mnemonic.mnemonicSeed), xPrivKey: HDExtendedKeyVersion.xprv.rawValue)
        return try HDKeychain(privateKey: rootKey).derivedKey(path: path).publicKey().extended()
    }

    /// Hands out the secret the account was made with.
    struct SecretExporter: IAccountSecretExporter {
        func canExport(account: WalletCore.Account) -> Bool {
            account.hasSecret
        }

        func withSecret<T: Sendable>(
            of account: WalletCore.Account,
            reason _: SecretExportReason,
            initiation _: SecretInitiation,
            _ body: @escaping @Sendable (borrowing AccountSecret) throws -> T
        ) async throws -> T {
            guard let secret = AccountSecret(accountType: account.type) else {
                throw AccountSignerError.secretUnavailable
            }

            return try body(secret)
        }
    }
}
