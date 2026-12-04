import Foundation
import MarketKit
import Testing
@testable import WalletCore
@testable import WalletZano

/// The Zano case of the app's `SwapExecutableTests`: executable(tokenIn:) must repackage exactly the fields the swap
/// send reads from the quote.
struct ZanoSwapExecutableTests {
    @Test func zanoQuoteMapsAllSendArguments() throws {
        let quote = ZanoSwapFinalQuote(
            expectedAmountOut: 2,
            recipient: nil,
            slippage: nil,
            amount: .value(4),
            address: "zano-addr",
            memo: "memo",
            fee: 0.1,
            transactionError: nil,
            toAddress: "to"
        )
        let token = Token(
            coin: Coin(uid: "test-coin", name: "Test", code: "TST"),
            blockchain: Blockchain(type: .zano, name: "Test", explorerUrl: nil),
            type: .native,
            decimals: 8
        )

        let executable = try #require(quote.executable(tokenIn: token) as? ZanoExecutable)

        #expect(executable.token == token)
        #expect(executable.address == "zano-addr")
        #expect(executable.amount.value == 4)
        #expect(executable.memo == "memo")
    }
}
