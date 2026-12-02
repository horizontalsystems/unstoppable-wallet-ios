import Foundation
import StellarKit
import Testing
@testable import WalletCore
@testable import WalletStellar

/// The Stellar-asset cases of the app's `AppValueUnlimitedParityTests`: a Stellar asset value renders its limit as
/// "no cap", and keeps the identity of its asset.
struct StellarAppValueTests {
    /// Stellar's largest amount: `Int64.max` stroops at 7 decimals
    private static let stellarUnlimited = Decimal(Int64.max) / 10_000_000
    private static let stellarIssuer = "GA5ZSEJYB37JRC5AVCIA5MOP4RHTM335X2KGX3IHOJAPP5RE34K4KZVN"

    @Test func stellarAssetValueAtItsLimitIsMax() {
        #expect(AppValue(asset: .asset(code: "USDC", issuer: Self.stellarIssuer), value: Self.stellarUnlimited).isMaxValue)
        #expect(AppValue(asset: .native, value: Self.stellarUnlimited).isMaxValue)
    }

    @Test func stellarAssetValueBelowItsLimitIsNotMax() {
        #expect(!AppValue(asset: .asset(code: "USDC", issuer: Self.stellarIssuer), value: Self.stellarUnlimited - 1).isMaxValue)
    }

    /// An asset unknown to the coin list keeps its identity: two values compare equal only for the same asset
    @Test func stellarAssetValuesAreEqualOnlyForTheSameAsset() {
        let otherIssuer = "GDUKMGUGDZQK6YHYA5Z6AY2G4XDSZPSZ3SW5UN3ARVMO6QSRDWP5YLEX"

        #expect(AppValue(asset: .asset(code: "USDC", issuer: Self.stellarIssuer), value: 1) == AppValue(asset: .asset(code: "USDC", issuer: Self.stellarIssuer), value: 1))
        #expect(AppValue(asset: .native, value: 1) == AppValue(asset: .native, value: 1))
        #expect(AppValue(asset: .asset(code: "USDC", issuer: Self.stellarIssuer), value: 1) != AppValue(asset: .asset(code: "USDC", issuer: otherIssuer), value: 1))
        #expect(AppValue(asset: .asset(code: "USDC", issuer: Self.stellarIssuer), value: 1) != AppValue(asset: .asset(code: "EURC", issuer: Self.stellarIssuer), value: 1))
        #expect(AppValue(asset: .asset(code: "XLM", issuer: Self.stellarIssuer), value: 1) != AppValue(asset: .native, value: 1))
    }
}
