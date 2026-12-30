import EvmKit
import Foundation
import HdWalletKit
import Testing
@testable import WalletCore

/// Pins the key derivation behind the EVM and Tron rows of the Private Keys screen. Vector: the Ethereum m/44'/60'/0'/0/0
/// key for the "abandon ... about" mnemonic. The Bitcoin extended keys are pinned by WalletBitcoinTests.
struct KeyDerivationTests {
    private static let mnemonic = AccountType.mnemonic(words: Array(repeating: "abandon", count: 11) + ["about"], salt: "", bip39Compliant: true)

    private static let bip84AccountPublicKey = "zpub6rFR7y4Q2AijBEqTUquhVz398htDFrtymD9xYYfG1m4wAcvPhXNfE3EfH1r1ADqtfSdVCToUG868RvUUkgDKf31mGDtKsAYz2oz2AGutZYs"

    @Test func evmPrivateKeyFromMnemonic() {
        #expect(Self.key(.evmPrivateKey, Self.mnemonic, evmChain: .ethereum) == "1ab42cc412b618bdea3a599e3c9bae199ebf030895b039e9db1e30dafb12b727")
    }

    @Test func rawPrivateKeysAreHexEncoded() {
        let data = Data((0 ..< 32).map { UInt8($0) })
        let hex = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"

        #expect(Self.key(.evmPrivateKey, .evmPrivateKey(data: data)) == hex)
        #expect(Self.key(.tronPrivateKey, .trcPrivateKey(data: data)) == hex)
    }

    @Test func unsupportedAccountTypesHaveNoSecretKey() throws {
        let evmAddress = AccountType.evmAddress(address: .init(raw: Data(repeating: 1, count: 20)))
        let hdExtendedKey = try AccountType.hdExtendedKey(key: HDExtendedKey(extendedKey: Self.bip84AccountPublicKey))

        for kind in [SecretKeyKind.evmPrivateKey, .tronPrivateKey] {
            #expect(Self.key(kind, evmAddress) == nil)
            #expect(Self.key(kind, hdExtendedKey) == nil)
        }
    }

    /// `nil` for an account without a secret too: it has nothing to export.
    private static func key(_ kind: SecretKeyKind, _ accountType: AccountType, evmChain: EvmKit.Chain? = nil) -> String? {
        AccountSecret(accountType: accountType).flatMap { kind.key(secret: $0, evmChain: evmChain) }
    }
}
