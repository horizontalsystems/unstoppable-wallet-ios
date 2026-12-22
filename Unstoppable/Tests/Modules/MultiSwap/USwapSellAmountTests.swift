import Foundation
import MarketKit
import Testing
@testable import WalletCore

/// The amount a route is previewed for: a builder may lower the entered one, and the lowered one is what the builder
/// is given and what the quote carries to the confirmation and the swap record.
struct USwapSellAmountTests {
    @Test func keepsTheEnteredAmountWhenNoBuilderAdjusts() async throws {
        let factory = USwapFinalQuoteFactory(builders: [PlainBuilder(), AdjustingBuilder(answer: nil)])

        #expect(try await factory.sellAmount(tokenIn: Self.token(.monero), amountIn: 1, transactionSettings: nil) == 1)
    }

    @Test func takesTheLoweredAmountOfTheBuilderThatAnswers() async throws {
        let factory = USwapFinalQuoteFactory(builders: [PlainBuilder(), AdjustingBuilder(answer: nil), AdjustingBuilder(answer: 0.9)])

        #expect(try await factory.sellAmount(tokenIn: Self.token(.monero), amountIn: 1, transactionSettings: nil) == 0.9)
    }

    @Test func passesTheTokenAndTheEnteredAmountToTheBuilder() async throws {
        let builder = AdjustingBuilder(answer: 0.9)
        let factory = USwapFinalQuoteFactory(builders: [builder])

        _ = try await factory.sellAmount(tokenIn: Self.token(.monero), amountIn: 1, transactionSettings: nil)

        #expect(builder.asked.map(\.amountIn) == [1])
        #expect(builder.asked.map(\.blockchainType) == [.monero])
    }

    /// The provider is never asked for more than was entered, nor for nothing.
    @Test(arguments: [Decimal(2), 0, -1])
    func ignoresAnAnswerThatIsNotALoweredAmount(answer: Decimal) async throws {
        let factory = USwapFinalQuoteFactory(builders: [AdjustingBuilder(answer: answer)])

        #expect(try await factory.sellAmount(tokenIn: Self.token(.monero), amountIn: 1, transactionSettings: nil) == 1)
    }

    /// A builder that cannot decide the amount now fails the confirmation before anything is previewed: the entered
    /// amount is not previewed in its place.
    @Test func throwsTheErrorOfABuilderThatCannotDecide() async {
        let failing = AdjustingBuilder(answer: nil, error: AdjustError())
        let later = AdjustingBuilder(answer: 0.9)
        let factory = USwapFinalQuoteFactory(builders: [failing, later])

        await #expect(throws: AdjustError.self) {
            _ = try await factory.sellAmount(tokenIn: Self.token(.monero), amountIn: 1, transactionSettings: nil)
        }
        #expect(later.asked.isEmpty)
    }

    /// The previewed amount is the one the builder builds the transfer for, and the one the quote carries: the
    /// confirmation shows `sellAmount` and the swap record keeps it.
    @Test func previewedAmountReachesTheBuilderAndTheQuote() async throws {
        let builder = AdjustingBuilder(answer: nil)
        let quote = try await Self.confirmation(amountIn: 0.9, builder: builder)

        #expect(builder.built.map(\.amountIn) == [0.9])
        #expect(quote.sellAmount == 0.9)
    }

    @Test func quoteCarriesNoSellAmountUntilItIsPreviewed() {
        let quote = SwapFinalQuote(expectedBuyAmount: 1, slippage: nil, recipient: nil, transactionError: nil, toAddress: Self.destination)

        #expect(quote.sellAmount == nil)
    }

    private static let destination = "0x1234567890abcdef1234567890abcdef12345678"

    private static func token(_ type: BlockchainType) -> Token {
        Token(coin: Coin(uid: type.uid, name: "Test", code: "TST"), blockchain: Blockchain(type: type, name: "Test", explorerUrl: nil), type: .native, decimals: 8)
    }

    private static func confirmation(amountIn: Decimal, builder: USwapFinalQuoteBuilder) async throws -> SwapFinalQuote {
        let execution = USwapMultiSwapApi.Execution.transfer(chain: "bitcoin", depositAddress: "vault", amount: amountIn, attachment: nil, unsignedTx: nil)
        let response = USwapMultiSwapApi.SwapResponse(expectedBuyAmount: 1, minBuyAmount: nil, buyAsset: nil, estimatedTime: nil, execution: execution, uuid: nil, approvalSpender: nil, previewToken: "preview-token")
        let request = USwapMultiSwapApi.SwapRequest(
            sellAsset: "BTC.BTC",
            buyAsset: "ETH.ETH",
            sellAmount: amountIn,
            slippage: 1,
            chainId: "bitcoin",
            providerId: "PROVIDER",
            destinationAddress: destination,
            sourceAddress: nil,
            refundAddress: nil
        )

        return try await USwapMultiSwapProvider.assembleFinalQuote(
            response: response,
            request: request,
            venueId: "PROVIDER",
            tokenIn: token(.bitcoin),
            tokenOut: token(.ethereum),
            amountIn: amountIn,
            slippage: 1,
            recipient: destination,
            transactionSettings: nil,
            finalQuoteFactory: USwapFinalQuoteFactory(builders: [builder])
        )
    }

    private struct AdjustError: Error {}

    /// A builder that does not adopt `USwapSellAmountAdjuster`.
    private struct PlainBuilder: USwapFinalQuoteBuilder {
        func supports(input _: USwapFinalQuoteFactory.Input) -> Bool {
            false
        }

        func build(input: USwapFinalQuoteFactory.Input) async throws -> SwapFinalQuote {
            SwapFinalQuote(expectedBuyAmount: input.response.expectedBuyAmount, slippage: input.slippage, recipient: input.recipient, transactionError: nil, toAddress: input.destinationAddress)
        }
    }

    private final class AdjustingBuilder: USwapFinalQuoteBuilder, USwapSellAmountAdjuster {
        private let answer: Decimal?
        private let error: Error?
        private(set) var asked = [(blockchainType: BlockchainType, amountIn: Decimal)]()
        private(set) var built = [USwapFinalQuoteFactory.Input]()

        init(answer: Decimal?, error: Error? = nil) {
            self.answer = answer
            self.error = error
        }

        func supports(input _: USwapFinalQuoteFactory.Input) -> Bool {
            true
        }

        func build(input: USwapFinalQuoteFactory.Input) async throws -> SwapFinalQuote {
            built.append(input)
            return SwapFinalQuote(expectedBuyAmount: input.response.expectedBuyAmount, slippage: input.slippage, recipient: input.recipient, transactionError: nil, toAddress: input.destinationAddress)
        }

        func sellAmount(tokenIn: Token, amountIn: Decimal, transactionSettings _: TransactionSettings?) async throws -> Decimal? {
            asked.append((tokenIn.blockchainType, amountIn))
            if let error {
                throw error
            }
            return answer
        }
    }
}
