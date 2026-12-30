import Foundation
import HdWalletKit
import Testing
@testable import WalletCore
@testable import WalletStellar

/// The Stellar part of the app's `KeyDerivationTests`: the secret seed the Private Keys screen shows.
struct StellarKeyDerivationTests {
    private static let bip32RootKey = "xprv9s21ZrQH143K3GJpoapnV8SFfukcVBSfeCficPSGfubmSFDxo1kuHnLisriDvSnRRuL2Qrg5ggqHKNVpxR86QEC8w35uxmGoggxtQTPvfUu"

    @Test func stellarSecretKeyFromMnemonic() {
        let secret = AccountSecret.mnemonic(
            words: "illness spike retreat truth genius clock brain pass fit cave bargain toe".components(separatedBy: " "),
            salt: "",
            bip39Compliant: true
        )

        #expect(StellarKitManager.secretSeed(secret: secret) == "SBGWSG6BTNCKCOB3DIFBGCVMUPQFYPA2G4O34RMTB343OYPXU5DJDVMN")
        #expect(StellarKitManager.secretSeed(secret: .stellarSecretKey(secretSeed: "SECRET")) == "SECRET")
    }

    @Test func unsupportedSecretsHaveNoSecretKey() throws {
        let hdExtendedKey = try AccountSecret.hdExtendedKey(key: HDExtendedKey(extendedKey: Self.bip32RootKey))

        #expect(StellarKitManager.secretSeed(secret: .evmPrivateKey(data: Data(repeating: 1, count: 32))) == nil)
        #expect(StellarKitManager.secretSeed(secret: hdExtendedKey) == nil)
    }
}
