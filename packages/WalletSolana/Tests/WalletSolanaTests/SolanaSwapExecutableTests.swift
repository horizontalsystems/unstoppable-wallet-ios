import Foundation
import MarketKit
import Testing
@testable import WalletCore
@testable import WalletSolana

/// The Solana case of the app's `SwapExecutableTests`: executable(tokenIn:) must repackage exactly the fields
/// the swap send reads from the quote.
struct SolanaSwapExecutableTests {
    private static func token(blockchainType: BlockchainType = .ethereum) -> Token {
        Token(
            coin: Coin(uid: "test-coin", name: "Test", code: "TST"),
            blockchain: Blockchain(type: blockchainType, name: "Test", explorerUrl: nil),
            type: .native,
            decimals: 8
        )
    }

    @Test func solanaQuoteCarriesTokenAndRawTransaction() throws {
        let rawTransaction = Data([0xAA, 0xBB])
        let quote = SolanaSwapFinalQuote(
            rawTransaction: rawTransaction,
            expectedAmountOut: 2,
            recipient: nil,
            slippage: nil,
            fee: 0.1,
            transactionError: nil,
            toAddress: "to",
            depositAddress: nil,
            providerSwapId: nil
        )
        let token = Self.token(blockchainType: .solana)

        let executable = try #require(quote.executable(tokenIn: token) as? SolanaExecutable)

        #expect(executable.token == token)
        guard case let .raw(executableRaw)? = executable.kind else {
            Issue.record("Expected a server-built raw executable")
            return
        }
        #expect(executableRaw == rawTransaction)
    }
}
