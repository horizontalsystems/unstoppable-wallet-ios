import Foundation
import HdWalletKit
import Testing
@testable import WalletCore
@testable import WalletStellar

/// The Stellar part of the app's `KeyDerivationTests`: the secret seed the Private Keys screen shows.
struct StellarKeyDerivationTests {
    private static let bip84AccountPublicKey = "zpub6rFR7y4Q2AijBEqTUquhVz398htDFrtymD9xYYfG1m4wAcvPhXNfE3EfH1r1ADqtfSdVCToUG868RvUUkgDKf31mGDtKsAYz2oz2AGutZYs"

    @Test func stellarSecretKeyFromMnemonic() {
        let accountType = AccountType.mnemonic(
            words: "illness spike retreat truth genius clock brain pass fit cave bargain toe".components(separatedBy: " "),
            salt: "",
            bip39Compliant: true
        )

        #expect(StellarKitManager.secretSeed(accountType: accountType) == "SBGWSG6BTNCKCOB3DIFBGCVMUPQFYPA2G4O34RMTB343OYPXU5DJDVMN")
        #expect(StellarKitManager.secretSeed(accountType: .stellarSecretKey(secretSeed: "SECRET")) == "SECRET")
    }

    @Test func unsupportedAccountTypesHaveNoSecretKey() throws {
        let evmAddress = AccountType.evmAddress(address: .init(raw: Data(repeating: 1, count: 20)))
        let hdExtendedKey = try AccountType.hdExtendedKey(key: HDExtendedKey(extendedKey: Self.bip84AccountPublicKey))

        #expect(StellarKitManager.secretSeed(accountType: evmAddress) == nil)
        #expect(StellarKitManager.secretSeed(accountType: hdExtendedKey) == nil)
    }
}
