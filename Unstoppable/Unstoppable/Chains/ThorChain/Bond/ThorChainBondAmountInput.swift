import Combine
import Foundation
import MarketKit
import WalletCore
import WalletThorChain

/// The RUNE amount of a bonding form, typed in RUNE or in the base currency.
@MainActor
final class ThorChainBondAmountInput: ObservableObject {
    private let decimals: Int
    private var cancellables = Set<AnyCancellable>()

    let currency: Currency
    @Published private(set) var amount: Decimal?
    @Published private(set) var coinPrice: CoinPrice?

    @Published var amountString = "" {
        didSet {
            guard !applyingInput else {
                return
            }

            mutateInput { $0.setAmountString(amountString, context: context) }
        }
    }

    @Published var fiatAmountString = "" {
        didSet {
            guard !applyingInput else {
                return
            }

            mutateInput { $0.setFiatAmountString(fiatAmountString, context: context) }
        }
    }

    private var input = AmountInputState()
    /// set while `mutateInput` writes the strings, so their observers do not feed them back
    private var applyingInput = false

    init(service: ThorChainBondService, amount: Decimal? = nil) {
        decimals = service.token.decimals
        currency = service.baseCurrency
        coinPrice = service.coinPrice

        service.coinPricePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.set(coinPrice: $0) }
            .store(in: &cancellables)

        if let amount {
            set(amount: amount)
        }
    }

    private var context: AmountInputState.Context {
        .init(rate: coinPrice?.value, decimals: decimals, roundInput: { $0 })
    }

    var isEmpty: Bool {
        amount == nil && amountString.isEmpty && fiatAmountString.isEmpty
    }

    /// Published also when the amount stays the same: choosing it again is a choice of its own.
    func set(amount: Decimal) {
        mutateInput(alwaysPublish: true) { $0.setAmount(amount, tokenMode: true, context: context) }
    }

    /// Rounded down: a percent of the balance never exceeds it.
    func set(percent: Int, of balance: Decimal) {
        set(amount: percent == 100 ? balance : (balance * Decimal(percent) / 100).roundedDown(decimal: decimals))
    }

    func clear() {
        mutateInput { $0.clear(context: context) }
    }

    private func set(coinPrice: CoinPrice) {
        self.coinPrice = coinPrice
        mutateInput { $0.rateChanged(context: context) }
    }

    private func mutateInput(alwaysPublish: Bool = false, _ body: (inout AmountInputState) -> Void) {
        var input = input
        body(&input)
        self.input = input

        applyingInput = true

        if amountString != input.amountString {
            amountString = input.amountString
        }

        if fiatAmountString != input.fiatAmountString {
            fiatAmountString = input.fiatAmountString
        }

        applyingInput = false

        if alwaysPublish || amount != input.amount {
            amount = input.amount
        }
    }
}
