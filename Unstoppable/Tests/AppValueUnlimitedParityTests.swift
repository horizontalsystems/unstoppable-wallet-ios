import BigInt
import Foundation
import MarketKit
import StellarKit
import Testing
@testable import WalletCore

/// `AppValue.isMaxValue` renders a limit as "no cap" (an infinity sign) in the send and transaction screens.
/// Stellar and XRP use their own "unlimited" trust-line value instead of the 256-bit maximum.
/// (`import StellarKit` builds the Stellar asset kind, which holds a kit value until it becomes kit-free.)
struct AppValueUnlimitedParityTests {
    /// Stellar's largest amount: `Int64.max` stroops at 7 decimals
    private static let stellarUnlimited = Decimal(Int64.max) / 10_000_000
    /// XrpKit's default TrustSet limit
    private static let xrpUnlimited = Decimal(string: "1000000000000000")!
    private static let stellarIssuer = "GA5ZSEJYB37JRC5AVCIA5MOP4RHTM335X2KGX3IHOJAPP5RE34K4KZVN"

    @Test func stellarTokenAtItsLimitIsMax() {
        #expect(AppValue(token: token(.stellar, .stellar(code: "USDC", issuer: Self.stellarIssuer), decimals: 7), value: Self.stellarUnlimited).isMaxValue)
        #expect(AppValue(token: token(.stellar, .native, decimals: 7), value: Self.stellarUnlimited).isMaxValue)
    }

    @Test func stellarTokenBelowItsLimitIsNotMax() {
        #expect(!AppValue(token: token(.stellar, .stellar(code: "USDC", issuer: Self.stellarIssuer), decimals: 7), value: Self.stellarUnlimited - 1).isMaxValue)
        #expect(!AppValue(token: token(.stellar, .stellar(code: "USDC", issuer: Self.stellarIssuer), decimals: 7), value: 100).isMaxValue)
    }

    @Test func xrpIssuedTokenAtItsLimitIsMax() {
        #expect(AppValue(token: token(.xrp, .xrpAsset(currency: "USD", issuer: "rIssuer"), decimals: 15), value: Self.xrpUnlimited).isMaxValue)
        #expect(AppValue(token: token(.xrp, .native, decimals: 6), value: Self.xrpUnlimited).isMaxValue)
    }

    @Test func xrpIssuedTokenBelowItsLimitIsNotMax() {
        #expect(!AppValue(token: token(.xrp, .xrpAsset(currency: "USD", issuer: "rIssuer"), decimals: 15), value: Self.xrpUnlimited - 1).isMaxValue)
        #expect(!AppValue(token: token(.xrp, .xrpAsset(currency: "USD", issuer: "rIssuer"), decimals: 15), value: 100).isMaxValue)
    }

    /// Stellar and XRP compare with their own limit only, never with the 256-bit maximum
    @Test func chainWithOwnLimitIgnoresTheGenericMax() {
        #expect(!AppValue(token: token(.stellar, .native, decimals: 7), value: Self.genericMax(decimals: 7)).isMaxValue)
        #expect(!AppValue(token: token(.xrp, .xrpAsset(currency: "USD", issuer: "rIssuer"), decimals: 15), value: Self.genericMax(decimals: 15)).isMaxValue)
    }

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

    @Test func ordinaryTokenAtTheGenericMaxIsMax() {
        #expect(AppValue(token: token(.ethereum, .eip20(address: "0xToken"), decimals: 18), value: Self.genericMax(decimals: 18)).isMaxValue)
    }

    @Test func ordinaryTokenBelowTheGenericMaxIsNotMax() {
        #expect(!AppValue(token: token(.ethereum, .eip20(address: "0xToken"), decimals: 18), value: 100).isMaxValue)
        // the Stellar and XRP limits mean nothing on another chain
        #expect(!AppValue(token: token(.ethereum, .eip20(address: "0xToken"), decimals: 18), value: Self.xrpUnlimited).isMaxValue)
        #expect(!AppValue(token: token(.ethereum, .eip20(address: "0xToken"), decimals: 7), value: Self.stellarUnlimited).isMaxValue)
    }

    private static func genericMax(decimals: Int) -> Decimal {
        let max = BigUInt(2).power(256) - 1
        return Decimal(sign: .plus, exponent: -decimals, significand: Decimal(string: max.description)!)
    }

    private func token(_ blockchainType: BlockchainType, _ tokenType: TokenType, decimals: Int) -> Token {
        Token(
            coin: Coin(uid: "coin", name: "Coin", code: "COIN"),
            blockchain: Blockchain(type: blockchainType, name: blockchainType.uid, explorerUrl: nil),
            type: tokenType,
            decimals: decimals
        )
    }
}
