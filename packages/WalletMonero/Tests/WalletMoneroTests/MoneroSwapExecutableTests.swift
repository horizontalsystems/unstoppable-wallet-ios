import Foundation
import MarketKit
import MoneroKit
import Testing
@testable import WalletCore
@testable import WalletMonero

/// The Monero case of the app's `SwapExecutableTests`: executable(tokenIn:) must repackage exactly the fields the swap
/// send reads from the quote.
struct MoneroSwapExecutableTests {
    private static func token() -> Token {
        Token(
            coin: Coin(uid: "test-coin", name: "Test", code: "TST"),
            blockchain: Blockchain(type: .monero, name: "Test", explorerUrl: nil),
            type: .native,
            decimals: 8
        )
    }

    @Test func moneroQuoteMapsAllSendArguments() throws {
        let quote = MoneroSwapFinalQuote(
            amountIn: 1,
            expectedAmountOut: 2,
            recipient: nil,
            slippage: nil,
            amount: .value(3),
            address: "monero-addr",
            memo: "memo",
            token: Self.token(),
            priority: .low,
            fee: 0.1,
            transactionError: nil,
            toAddress: "to"
        )
        let token = Self.token()

        let executable = try #require(quote.executable(tokenIn: token) as? MoneroExecutable)

        #expect(executable.token == token)
        #expect(executable.address == "monero-addr")
        #expect(executable.amount.value == 3)
        #expect(executable.priority == .low)
        #expect(executable.memo == "memo")
    }
}
