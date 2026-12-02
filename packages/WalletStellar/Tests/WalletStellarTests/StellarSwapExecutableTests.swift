import MarketKit
import Testing
@testable import WalletCore
@testable import WalletStellar

/// The Stellar case of the app's `SwapExecutableTests`: executable(tokenIn:) must repackage exactly the fields
/// the swap send reads from the quote.
struct StellarSwapExecutableTests {
    @Test func stellarQuoteCarriesTokenInAndTransactionData() throws {
        // the broadcaster passes the handler's tokenIn to StellarSendHelper.send, NOT the quote's stored token
        let storedToken = Token(
            coin: Coin(uid: "test-coin", name: "Test", code: "TST"),
            blockchain: Blockchain(type: .stellar, name: "Test", explorerUrl: nil),
            type: .native,
            decimals: 8
        )
        let tokenIn = Token(
            coin: Coin(uid: "other-coin", name: "Other", code: "OTH"),
            blockchain: Blockchain(type: .stellar, name: "Stellar", explorerUrl: nil),
            type: .native,
            decimals: 7
        )
        let quote = StellarSwapFinalQuote(
            amountIn: 1,
            expectedAmountOut: 2,
            recipient: nil,
            slippage: nil,
            transactionData: .envelope("xdr-envelope"),
            token: storedToken,
            fee: 0.1,
            transactionError: nil,
            toAddress: "to"
        )

        let executable = try #require(quote.executable(tokenIn: tokenIn) as? StellarExecutable)

        #expect(executable.token == tokenIn)
        guard case let .envelope(envelope) = executable.transactionData else {
            Issue.record("expected .envelope")
            return
        }
        #expect(envelope == "xdr-envelope")
    }
}
