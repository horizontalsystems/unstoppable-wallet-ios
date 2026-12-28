import Foundation

/// The amount / fiat input of a form as one value: the typed texts, the values parsed from them and whether the
/// fiat field leads. Typing in one field rewrites the other; a text is rewritten only when its value differs, so a
/// half-typed `0.` or a lone separator stays as typed. Shared by the Send tabs and the CrossPay tab of Swap.
public struct AmountInputState: Equatable {
    public struct Context {
        /// the coin price in the base currency; nil is "no rate"
        public let rate: Decimal?
        /// fraction digits for percent and fiat-derived amounts; nil leaves them unrounded
        public let decimals: Int?
        /// applied to a typed amount before it is compared with and assigned to `amount`
        public let roundInput: (Decimal?) -> Decimal?

        public init(rate: Decimal?, decimals: Int?, roundInput: @escaping (Decimal?) -> Decimal?) {
            self.rate = rate
            self.decimals = decimals
            self.roundInput = roundInput
        }
    }

    public private(set) var amount: Decimal?
    public private(set) var amountString = ""
    public private(set) var fiatAmount: Decimal?
    public private(set) var fiatAmountString = ""
    public private(set) var enteringFiat = false

    public init() {}

    public mutating func setAmountString(_ string: String, context: Context) {
        amountString = string

        let amount = context.roundInput(Self.amount(from: string))

        guard amount != self.amount else {
            return
        }

        enteringFiat = false
        apply(amount: amount, context: context)
    }

    public mutating func setFiatAmountString(_ string: String, context: Context) {
        fiatAmountString = string

        let fiatAmount = Self.fiatAmount(from: string)

        guard fiatAmount != self.fiatAmount else {
            return
        }

        enteringFiat = true
        apply(fiatAmount: fiatAmount, context: context)
    }

    /// A value set by code (predefined amount, percent / MAX); `tokenMode: true` leaves fiat mode first
    public mutating func setAmount(_ amount: Decimal?, tokenMode: Bool, context: Context) {
        if tokenMode {
            enteringFiat = false
        }

        apply(amount: amount, context: context)
    }

    /// Call after the rate changed or disappeared
    public mutating func rateChanged(context: Context) {
        // the rate is gone while the fiat amount is typed: switch to the token amount and keep its last value;
        // the sync below then empties the fiat amount without touching the amount
        if context.rate == nil, enteringFiat {
            enteringFiat = false
        }

        syncFiatAmount(context: context)

        // a lone decimal separator parses to nil, so the sync leaves it behind: no rate, no fiat text
        if context.rate == nil, !fiatAmountString.isEmpty {
            fiatAmountString = ""
        }
    }

    /// Call after the base currency changed, with the new currency's rate (nil until it is known): the token amount
    /// stays and leads, and the fiat amount is its value in the new currency. A fiat amount typed in the old currency is
    /// not carried over as a number in the new one
    public mutating func currencyChanged(context: Context) {
        enteringFiat = false
        rateChanged(context: context)
    }

    /// Clears the field being typed in: the fiat amount in fiat mode (which clears the amount through the sync),
    /// the amount otherwise
    public mutating func clear(context: Context) {
        if enteringFiat {
            setFiatAmountString("", context: context)
        } else {
            setAmountString("", context: context)
        }

        // a text holding no value, such as a lone decimal separator, is never rewritten by the syncs
        if amount == nil, !amountString.isEmpty {
            amountString = ""
        }

        if fiatAmount == nil, !fiatAmountString.isEmpty {
            fiatAmountString = ""
        }
    }

    /// Back to token mode with both amounts empty: unlike `clear`, fiat mode is never kept
    public mutating func reset(context: Context) {
        enteringFiat = false
        setAmountString("", context: context)
        apply(fiatAmount: nil, context: context)
        fiatAmountString = ""
    }

    /// Takes over another form's input, as typed: its text and mode where this form can follow them, its amount
    /// otherwise. Afterwards this form shows what the other shows for that amount: in fiat mode its fiat text, in
    /// token mode its amount text with the fiat at the current rate
    public mutating func adopt(_ other: AmountInputState, context: Context) {
        if other.amount == nil, other.amountString.isEmpty, other.fiatAmountString.isEmpty {
            reset(context: context)
        } else if other.enteringFiat, context.rate != nil {
            enteringFiat = true
            setFiatAmountString(other.fiatAmountString, context: context)

            // a fiat text equal to this form's fiat amount stops at its guard: the amount still follows the source
            let amount = context.roundInput(other.amount)

            if self.amount != amount {
                apply(amount: amount, context: context)
            }
        } else {
            enteringFiat = false
            setAmountString(other.amountString, context: context)

            let amount = context.roundInput(other.amount)

            if self.amount != amount {
                apply(amount: amount, context: context)
            }

            // an amount equal to this form's stops at the guards above, which leaves a fiat amount from an earlier
            // rate or from fiat mode: the token amount now leads, so its fiat is worked out at the current rate
            syncFiatAmount(context: context)
        }
    }
}

private extension AmountInputState {
    /// `0` is no amount
    static func amount(from string: String) -> Decimal? {
        let amount = AmountDecimalParser.parseAnyDecimal(from: string)
        return amount == 0 ? nil : amount
    }

    static func fiatAmount(from string: String) -> Decimal? {
        AmountDecimalParser.parseAnyDecimal(from: string)?.rounded(decimal: 2)
    }

    mutating func apply(amount: Decimal?, context: Context) {
        self.amount = amount

        syncFiatAmount(context: context)

        if Self.amount(from: amountString) != amount {
            // goes through the typed-text path, as an assigned text would: a value finer than `roundInput`
            // allows is rounded there
            setAmountString(AmountDecimalParser.string(from: amount), context: context)
        }
    }

    mutating func apply(fiatAmount: Decimal?, context: Context) {
        self.fiatAmount = fiatAmount

        syncAmount(context: context)

        if Self.fiatAmount(from: fiatAmountString) != fiatAmount {
            fiatAmountString = AmountDecimalParser.string(from: fiatAmount)
        }
    }

    mutating func syncAmount(context: Context) {
        guard enteringFiat else {
            return
        }

        guard let rate = context.rate, let fiatAmount else {
            apply(amount: nil, context: context)
            return
        }

        let amount = fiatAmount / rate
        apply(amount: context.decimals.map { amount.roundedDown(decimal: $0) } ?? amount, context: context)
    }

    mutating func syncFiatAmount(context: Context) {
        guard !enteringFiat else {
            return
        }

        guard let rate = context.rate, let amount else {
            apply(fiatAmount: nil, context: context)
            return
        }

        apply(fiatAmount: (amount * rate).rounded(decimal: 2), context: context)
    }
}
