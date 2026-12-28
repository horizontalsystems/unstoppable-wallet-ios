import BitcoinCore
import MarketKit
import Testing
@testable import WalletBitcoin
import WalletCore

/// `executable(tokenIn:)` repackages exactly the fields the broadcaster reads from the quote.
struct UtxoSwapExecutableTests {
    private static func token(blockchainType: BlockchainType) -> Token {
        Token(
            coin: Coin(uid: "test-coin", name: "Test", code: "TST"),
            blockchain: Blockchain(type: blockchainType, name: "Test", explorerUrl: nil),
            type: .native,
            decimals: 8
        )
    }

    @Test func utxoQuoteCarriesTokenAndSendParameters() throws {
        let sendParameters = SendParameters(address: "addr", value: 1000, feeRate: 10, memo: "m")
        let quote = UtxoSwapFinalQuote(
            expectedBuyAmount: 1,
            sendParameters: sendParameters,
            slippage: 1,
            recipient: nil,
            transactionError: nil,
            fee: 0.1,
            toAddress: "to"
        )
        let token = Self.token(blockchainType: .bitcoin)

        let executable = try #require(quote.executable(tokenIn: token) as? UtxoExecutable)

        #expect(executable.token == token)
        #expect(executable.sendParameters === sendParameters)
    }
}
