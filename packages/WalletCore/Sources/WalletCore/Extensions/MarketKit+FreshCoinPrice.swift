import Combine
import MarketKit

/// The rate rule of the send and swap amount inputs: a price is accepted only when it is not expired and its value is
/// above zero. A held rate is never expired against the clock; it is only set from an accepted price. A missing,
/// expired or non-positive price at start is no rate; later an accepted price fills it or replaces it.
public extension MarketKit.Kit {
    /// The stored price, or nil when it is missing, expired or not above zero.
    func freshCoinPrice(coinUid: String, currencyCode: String) -> CoinPrice? {
        coinPrice(coinUid: coinUid, currencyCode: currencyCode).flatMap { Self.isAccepted($0) ? $0 : nil }
    }

    /// Price updates without the expired ones, which MarketKit re-emits from storage when a sync fails, and without
    /// the ones not above zero, so a held rate is kept rather than replaced by them.
    func freshCoinPricePublisher(coinUid: String, currencyCode: String) -> AnyPublisher<CoinPrice, Never> {
        coinPricePublisher(coinUid: coinUid, currencyCode: currencyCode)
            .filter { Self.isAccepted($0) }
            .eraseToAnyPublisher()
    }

    private static func isAccepted(_ coinPrice: CoinPrice) -> Bool {
        !coinPrice.expired && coinPrice.value > 0
    }
}
