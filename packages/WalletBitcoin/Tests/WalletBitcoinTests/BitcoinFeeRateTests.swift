import Testing
@testable import WalletBitcoin

struct BitcoinFeeRateTests {
    @Test func bitcoinRecommendedRate() {
        #expect(BitcoinFeeRateProvider.recommendedRate(fastest: 20, halfHour: 10) == 20)
        #expect(BitcoinFeeRateProvider.recommendedRate(fastest: 0, halfHour: 10) == 10)
        #expect(BitcoinFeeRateProvider.recommendedRate(fastest: 8, halfHour: 10) == 10)
    }
}
