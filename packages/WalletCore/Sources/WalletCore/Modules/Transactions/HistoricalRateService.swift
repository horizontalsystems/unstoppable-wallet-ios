import Combine
import Foundation
import HsExtensions
import MarketKit
import RxRelay
import RxSwift

class HistoricalRateService {
    private let marketKit: MarketKit.Kit
    private var cancellables = Set<AnyCancellable>()
    private var tasks = Set<AnyTask>()

    private var generation = UUID()
    private var currency: Currency
    private var rates = [RateKey: CurrencyValue]()

    private let rateUpdatedRelay = PublishRelay<(RateKey, CurrencyValue)>()
    private let ratesChangedRelay = PublishRelay<Void>()

    private let queue = DispatchQueue(label: "\(AppConfig.label).transactions-historical-rate-service-queue", qos: .userInitiated)

    init(marketKit: MarketKit.Kit, currencyManager: CurrencyManager) {
        self.marketKit = marketKit
        currency = currencyManager.baseCurrency

        currencyManager.$baseCurrency
            .sink { [weak self] currency in
                self?.handleUpdated(currency: currency)
            }
            .store(in: &cancellables)
    }

    private func handleUpdated(currency: Currency) {
        queue.async {
            guard self.currency != currency else { return }
            self.generation = UUID()
            self.tasks.removeAll()
            self.currency = currency
            self.rates = [:]
            self.ratesChangedRelay.accept(())
        }
    }

    private func handle(key: RateKey, rate: Decimal, generation: UUID) {
        queue.async {
            guard generation == self.generation else { return }
            let rate = CurrencyValue(currency: self.currency, value: rate)
            self.rates[key] = rate
            self.rateUpdatedRelay.accept((key, rate))
        }
    }

    private func fetch(key: RateKey) {
        Task { [weak self, marketKit, currency, generation] in
            let rate = try await marketKit.coinHistoricalPriceValue(coinUid: key.token.coin.uid, currencyCode: currency.code, timestamp: key.date.timeIntervalSince1970)
            self?.handle(key: key, rate: rate, generation: generation)
        }.store(in: &tasks)
    }
}

extension HistoricalRateService {
    var rateUpdatedObservable: Observable<(RateKey, CurrencyValue)> {
        rateUpdatedRelay.asObservable()
    }

    var ratesChangedObservable: Observable<Void> {
        ratesChangedRelay.asObservable()
    }

    func rate(key: RateKey) -> CurrencyValue? {
        queue.sync {
            if let currencyValue = rates[key] {
                return currencyValue
            }

            guard !key.token.isCustom else {
                return nil
            }

            if let value = marketKit.cachedCoinHistoricalPriceValue(coinUid: key.token.coin.uid, currencyCode: currency.code, timestamp: key.date.timeIntervalSince1970) {
                let currencyValue = CurrencyValue(currency: currency, value: value)
                rates[key] = currencyValue
                return currencyValue
            }

            return nil
        }
    }

    func fetchRate(key: RateKey) {
        guard !key.token.isCustom else {
            return
        }

        queue.async {
            if self.rates[key] == nil {
                self.fetch(key: key)
            }
        }
    }
}

struct RateKey: Hashable {
    let token: Token
    let date: Date

    func hash(into hasher: inout Hasher) {
        hasher.combine(token)
        hasher.combine(date)
    }
}
