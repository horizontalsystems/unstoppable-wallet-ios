import BigInt
import Foundation
import MarketKit
import Testing
import TonAPI
@testable import WalletTon

/// The swap must not spend more tonapi.io requests than a send: the commit reuses the preview's fee, the balance
/// is checked locally, and a 429 on the reads behind the signed message is waited out.
struct TonRateLimitTests {
    private struct OtherError: Error {}

    private func token(code: String) -> Token {
        Token(
            coin: Coin(uid: code, name: code, code: code),
            blockchain: Blockchain(type: .ton, name: "TON", explorerUrl: nil),
            type: .native,
            decimals: 9
        )
    }

    private var rateLimited: Error {
        ErrorResponse.error(429, nil, nil, OtherError())
    }

    @Test func feeCacheReturnsFeeOnlyForSameTransfer() {
        let cache = TonSwapFeeCache()
        let key = TonSwapFeeCache.Key(token: token(code: "A"), amountIn: 1)

        #expect(cache.fee(key: key) == nil)

        cache.set(fee: 0.01, key: key)

        #expect(cache.fee(key: key) == 0.01)
        #expect(cache.fee(key: .init(token: token(code: "A"), amountIn: 2)) == nil)
        #expect(cache.fee(key: .init(token: token(code: "B"), amountIn: 1)) == nil)
    }

    @Test func balanceCoversValueAndFee() throws {
        try TonSendHelper.validateBalance(balance: 110, totalValue: 100, fee: 10)

        #expect(throws: TonSendHelper.TransactionError.self) {
            try TonSendHelper.validateBalance(balance: 109, totalValue: 100, fee: 10)
        }
    }

    @Test func rateLimitIsRetriedAfterEachDelay() async throws {
        var attempts = 0
        var slept = [TimeInterval]()

        let result = try await TonSendHelper.retryingRateLimit(delays: [2, 4], sleep: { slept.append($0) }) {
            attempts += 1
            if attempts < 3 {
                throw rateLimited
            }
            return "boc"
        }

        #expect(result == "boc")
        #expect(attempts == 3)
        #expect(slept == [2, 4])
    }

    @Test func rateLimitGivesUpAfterLastDelay() async {
        var attempts = 0

        await #expect(throws: ErrorResponse.self) {
            try await TonSendHelper.retryingRateLimit(delays: [2, 4], sleep: { _ in }) {
                attempts += 1
                throw rateLimited
            }
        }

        #expect(attempts == 3)
    }

    @Test func otherErrorsAreNotRetried() async {
        var attempts = 0

        await #expect(throws: OtherError.self) {
            try await TonSendHelper.retryingRateLimit(delays: [2, 4], sleep: { _ in }) {
                attempts += 1
                throw OtherError()
            }
        }

        #expect(attempts == 1)
        #expect(!TonSendHelper.isRateLimited(error: ErrorResponse.error(500, nil, nil, OtherError())))
    }
}
