import Foundation
import Testing
@testable import WalletCore

struct AmountInputStateTests {
    // MARK: typing the amount

    @Test func typedAmountFillsFiatAndKeepsText() {
        var state = AmountInputState()
        state.setAmountString(Self.text("1.5"), context: Self.context(rate: 2))

        #expect(state.amount == Self.decimal("1.5"))
        #expect(state.fiatAmount == 3)
        #expect(state.fiatAmountString == Self.text("3"))
        #expect(state.amountString == Self.text("1.5"))
        #expect(!state.enteringFiat)
    }

    @Test func zeroAndHalfTypedZeroAreNoAmount() {
        var state = AmountInputState()
        state.setAmountString("0", context: Self.context(rate: 2))

        #expect(state.amount == nil)
        #expect(state.amountString == "0")
        #expect(state.fiatAmount == nil)

        state.setAmountString("0" + Self.separator, context: Self.context(rate: 2))

        #expect(state.amount == nil)
        #expect(state.amountString == "0" + Self.separator)
        #expect(state.fiatAmount == nil)
        #expect(state.fiatAmountString.isEmpty)
    }

    @Test func loneSeparatorStaysUntilCleared() {
        var state = AmountInputState()
        state.setAmountString(Self.separator, context: Self.context(rate: 2))

        #expect(state.amount == nil)
        #expect(state.amountString == Self.separator)

        state.clear(context: Self.context(rate: 2))

        #expect(state.amountString.isEmpty)
    }

    @Test func roundedInputIgnoresDigitsBeyondPrecision() {
        let context = Self.context(rate: 2, roundInput: { $0?.roundedDown(decimal: 6) })
        var state = AmountInputState()
        state.setAmountString(Self.text("1.123456"), context: context)
        state.setAmountString(Self.text("1.1234567"), context: context)

        #expect(state.amount == Self.decimal("1.123456"))
        #expect(state.amountString == Self.text("1.1234567"))
    }

    // MARK: typing the fiat amount

    @Test func typedFiatDerivesAmountRoundedDown() {
        var state = AmountInputState()
        state.setFiatAmountString("10", context: Self.context(rate: 3, decimals: 2))

        #expect(state.enteringFiat)
        #expect(state.amount == Self.decimal("3.33"))
        #expect(state.amountString == Self.text("3.33"))
        #expect(state.fiatAmountString == "10")
    }

    @Test func typedFiatIsRoundedToCents() {
        var state = AmountInputState()
        state.setFiatAmountString(Self.text("1.239"), context: Self.context(rate: 3, decimals: 2))

        #expect(state.fiatAmount == Self.decimal("1.24"))
        #expect(state.fiatAmountString == Self.text("1.239"))
    }

    @Test func fiatDerivedAmountUnroundedWithoutDecimals() {
        var state = AmountInputState()
        state.setFiatAmountString("10", context: Self.context(rate: 3, decimals: nil))

        #expect(state.amount == Decimal(10) / Decimal(3))
    }

    // MARK: rate

    @Test func rateLostInFiatModeKeepsAmount() {
        var state = AmountInputState()
        state.setFiatAmountString("10", context: Self.context(rate: 3, decimals: 2))
        state.rateChanged(context: Self.context(rate: nil, decimals: 2))

        #expect(!state.enteringFiat)
        #expect(state.amount == Self.decimal("3.33"))
        #expect(state.fiatAmount == nil)
        #expect(state.fiatAmountString.isEmpty)
    }

    @Test func rateChangedInTokenModeRecomputesFiat() {
        var state = AmountInputState()
        state.setAmountString(Self.text("1.5"), context: Self.context(rate: 2))
        state.rateChanged(context: Self.context(rate: 4))

        #expect(state.amount == Self.decimal("1.5"))
        #expect(state.fiatAmount == 6)
        #expect(state.fiatAmountString == Self.text("6"))
    }

    /// As before the extraction: a new rate does not touch the amount derived from a typed fiat amount
    @Test func rateChangedInFiatModeKeepsBothAmounts() {
        var state = AmountInputState()
        state.setFiatAmountString("10", context: Self.context(rate: 3, decimals: 2))
        state.rateChanged(context: Self.context(rate: 5, decimals: 2))

        #expect(state.enteringFiat)
        #expect(state.amount == Self.decimal("3.33"))
        #expect(state.fiatAmount == 10)
        #expect(state.fiatAmountString == "10")
    }

    @Test func currencyChangedInFiatModeKeepsAmountAndRecomputesFiat() {
        var state = AmountInputState()
        state.setFiatAmountString("10", context: Self.context(rate: 2, decimals: 2))

        #expect(state.amount == 5)

        // the new currency's rate is not known yet: no fiat, the amount stays
        state.currencyChanged(context: Self.context(rate: nil, decimals: 2))

        #expect(!state.enteringFiat)
        #expect(state.amount == 5)
        #expect(state.amountString == Self.text("5"))
        #expect(state.fiatAmount == nil)
        #expect(state.fiatAmountString.isEmpty)

        // its rate arrives: the fiat is the amount's value in it
        state.rateChanged(context: Self.context(rate: 3, decimals: 2))

        #expect(state.amount == 5)
        #expect(state.fiatAmount == 15)
        #expect(state.fiatAmountString == "15")
    }

    @Test func currencyChangedWithKnownRateRecomputesFiatAtOnce() {
        var state = AmountInputState()
        state.setFiatAmountString("10", context: Self.context(rate: 2, decimals: 2))
        state.currencyChanged(context: Self.context(rate: 4, decimals: 2))

        #expect(!state.enteringFiat)
        #expect(state.amount == 5)
        #expect(state.fiatAmount == 20)
        #expect(state.fiatAmountString == "20")
    }

    @Test func noRateGivesNoFiatAndNoAmountFromFiat() {
        var state = AmountInputState()
        state.setAmountString(Self.text("1.5"), context: Self.context(rate: nil))

        #expect(state.fiatAmount == nil)

        state.setFiatAmountString("10", context: Self.context(rate: nil))

        #expect(state.enteringFiat)
        #expect(state.amount == nil)
        #expect(state.amountString.isEmpty)
    }

    // MARK: amounts set by code

    @Test func amountSetInTokenModeLeavesFiatMode() {
        let context = Self.context(rate: 3, decimals: 2)
        var state = AmountInputState()
        state.setFiatAmountString("10", context: context)
        state.setAmount(Self.decimal("0.5"), tokenMode: true, context: context)

        #expect(!state.enteringFiat)
        #expect(state.amount == Self.decimal("0.5"))
        #expect(state.amountString == Self.text("0.5"))
        #expect(state.fiatAmount == Self.decimal("1.5"))
        #expect(state.fiatAmountString == Self.text("1.5"))
    }

    @Test func nilAmountEmptiesBothTexts() {
        let context = Self.context(rate: 2)
        var state = AmountInputState()
        state.setAmountString(Self.text("1.5"), context: context)
        state.setAmount(nil, tokenMode: false, context: context)

        #expect(state.amount == nil)
        #expect(state.fiatAmount == nil)
        #expect(state.amountString.isEmpty)
        #expect(state.fiatAmountString.isEmpty)
    }

    // MARK: clear and reset

    @Test func clearInTokenModeEmptiesEverything() {
        let context = Self.context(rate: 2)
        var state = AmountInputState()
        state.setAmountString(Self.text("1.5"), context: context)
        state.clear(context: context)

        #expect(state == AmountInputState())
    }

    @Test func clearInFiatModeEmptiesEverythingAndKeepsMode() {
        let context = Self.context(rate: 3, decimals: 2)
        var state = AmountInputState()
        state.setFiatAmountString("10", context: context)
        state.clear(context: context)

        #expect(state.enteringFiat)
        #expect(state.amount == nil)
        #expect(state.fiatAmount == nil)
        #expect(state.amountString.isEmpty)
        #expect(state.fiatAmountString.isEmpty)
    }

    @Test func resetLeavesFiatMode() {
        let context = Self.context(rate: 3, decimals: 2)
        var state = AmountInputState()
        state.setFiatAmountString("10", context: context)
        state.reset(context: context)

        #expect(state == AmountInputState())
    }

    // MARK: adopt

    @Test func adoptCopiesTypedTextInTokenMode() {
        let context = Self.context(rate: 2)
        var source = AmountInputState()
        source.setAmountString("0" + Self.separator, context: context)

        var target = AmountInputState()
        target.adopt(source, context: context)

        #expect(target.amountString == "0" + Self.separator)
        #expect(target.amount == nil)

        source.setAmountString(Self.text("1.5"), context: context)
        target.adopt(source, context: context)

        #expect(target == source)
    }

    @Test func adoptCopiesFiatTextAndModeWithRate() {
        let context = Self.context(rate: 3, decimals: 2)
        var source = AmountInputState()
        source.setFiatAmountString("10", context: context)

        var target = AmountInputState()
        target.adopt(source, context: context)

        #expect(target.enteringFiat)
        #expect(target.fiatAmountString == "10")
        #expect(target.amount == Self.decimal("3.33"))
    }

    /// the target's fiat amount already equals the source's fiat text, its token amount does not
    @Test func adoptInFiatModeTakesAmountWhenFiatIsEqual() {
        let context = Self.context(rate: 3, decimals: 2)
        var source = AmountInputState()
        source.setFiatAmountString("10", context: context)

        var target = AmountInputState()
        target.setAmountString(Self.text("3.333"), context: Self.context(rate: 3, decimals: 8))

        #expect(target.fiatAmount == 10)
        #expect(target.amount == Self.decimal("3.333"))

        target.adopt(source, context: context)

        #expect(target.enteringFiat)
        #expect(target.fiatAmountString == "10")
        #expect(target.amount == Self.decimal("3.33"))
        #expect(target.amountString == Self.text("3.33"))
    }

    @Test func adoptInTokenModeRecomputesFiatWhenAmountIsEqual() {
        // Standard types fiat 10 at rate 2; Private takes it over (both hold 5)
        var standard = AmountInputState()
        standard.setFiatAmountString("10", context: Self.context(rate: 2))

        var privateSend = AmountInputState()
        privateSend.adopt(standard, context: Self.context(rate: 2))

        #expect(privateSend.amount == 5)

        // the rate becomes 2.01: a fiat-led amount is not recomputed
        let context = Self.context(rate: Self.decimal("2.01"))
        standard.rateChanged(context: context)
        privateSend.rateChanged(context: context)

        #expect(standard.fiatAmountString == "10")
        #expect(standard.amount == 5)

        // Private edits the token amount to 6 and back to 5
        privateSend.setAmountString("6", context: context)
        privateSend.setAmountString("5", context: context)

        #expect(privateSend.fiatAmountString == Self.text("10.05"))

        standard.adopt(privateSend, context: context)

        #expect(!standard.enteringFiat)
        #expect(standard.amount == 5)
        #expect(standard.amountString == "5")
        #expect(standard.fiatAmount == Self.decimal("10.05"))
        #expect(standard.fiatAmountString == Self.text("10.05"))
    }

    @Test func adoptFallsBackToAmountWithoutRate() {
        var source = AmountInputState()
        source.setFiatAmountString("10", context: Self.context(rate: 3, decimals: 2))

        var target = AmountInputState()
        target.adopt(source, context: Self.context(rate: nil, decimals: 2))

        #expect(!target.enteringFiat)
        #expect(target.amount == Self.decimal("3.33"))
        #expect(target.fiatAmount == nil)
    }

    @Test func adoptEmptySourceResets() {
        let context = Self.context(rate: 3, decimals: 2)
        var target = AmountInputState()
        target.setFiatAmountString("10", context: context)
        target.adopt(AmountInputState(), context: context)

        #expect(target == AmountInputState())
    }

    @Test func adoptIdenticalStateChangesNothing() {
        let context = Self.context(rate: 3, decimals: 2)
        var state = AmountInputState()
        state.setFiatAmountString("10", context: context)
        let before = state
        state.adopt(before, context: context)

        #expect(state == before)
    }
}

extension AmountInputStateTests {
    private static let separator = Locale.current.decimalSeparator ?? "."

    private static func decimal(_ string: String) -> Decimal {
        Decimal(string: string)!
    }

    /// the text a user types for the value, in the current locale
    private static func text(_ string: String) -> String {
        AmountDecimalParser.string(from: decimal(string))
    }

    private static func context(rate: Decimal?, decimals: Int? = 8, roundInput: @escaping (Decimal?) -> Decimal? = { $0 }) -> AmountInputState.Context {
        .init(rate: rate, decimals: decimals, roundInput: roundInput)
    }
}
