import Foundation
import MarketKit
import Testing
@testable import WalletCore
@testable import WalletTon

/// The TON case of the app's `SwapExecutableTests`: executable(tokenIn:) must repackage exactly the fields the swap
/// send reads from the quote.
struct TonSwapExecutableTests {
    @Test func tonQuoteCarriesTransactionParam() throws {
        let json = """
        {"messages": [], "valid_until": 123, "from": "0:0000000000000000000000000000000000000000000000000000000000000000", "network": "-239"}
        """
        let param = try JSONDecoder().decode(SendTransactionParam.self, from: Data(json.utf8))
        let quote = TonSwapFinalQuote(
            amountIn: 1,
            expectedAmountOut: 2,
            recipient: nil,
            slippage: 1,
            transactionParam: param,
            fee: 0.01,
            transactionError: nil,
            toAddress: "to"
        )
        let token = Token(
            coin: Coin(uid: "test-coin", name: "Test", code: "TST"),
            blockchain: Blockchain(type: .ton, name: "Test", explorerUrl: nil),
            type: .native,
            decimals: 8
        )

        let executable = try #require(quote.executable(tokenIn: token) as? TonExecutable)

        guard case let .param(transactionParam)? = executable.kind else {
            Issue.record("Expected a server-built param executable")
            return
        }

        #expect(transactionParam.validUntil == 123)
        #expect(transactionParam.messages.isEmpty)
    }
}
