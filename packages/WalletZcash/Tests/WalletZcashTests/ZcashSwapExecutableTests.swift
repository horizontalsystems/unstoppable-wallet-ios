import Foundation
import MarketKit
import Testing
@testable import WalletCore
@testable import WalletZcash

/// The Zcash case of the app's `SwapExecutableTests`: executable(tokenIn:) must repackage exactly the fields the swap
/// send reads from the quote.
struct ZcashSwapExecutableTests {
    private static func token() -> Token {
        Token(
            coin: Coin(uid: "test-coin", name: "Test", code: "TST"),
            blockchain: Blockchain(type: .zcash, name: "Test", explorerUrl: nil),
            type: .native,
            decimals: 8
        )
    }

    @Test func zcashQuoteCarriesTokenAndProposal() throws {
        // Proposal wraps an FFI type and is not constructible in tests; nil verifies the pass-through shape
        let quote = ZcashSwapFinalQuote(
            expectedBuyAmount: 1,
            proposal: nil,
            slippage: 1,
            recipient: nil,
            transactionError: nil,
            fee: 0.001,
            toAddress: "to"
        )
        let token = Self.token()

        let executable = try #require(quote.executable(tokenIn: token) as? ZcashExecutable)

        #expect(executable.token == token)
        #expect(executable.proposal == nil)
    }
}
