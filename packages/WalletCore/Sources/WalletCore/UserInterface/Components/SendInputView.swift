import MarketKit
import SwiftUI
import UIKit

public struct SendInputView<FocusField: Hashable>: View {
    let token: Token?
    let amountDecimals: Int
    @Binding var amountString: String
    @Binding var fiatAmountString: String
    let coinPrice: CoinPrice?
    let currency: Currency
    var focusedField: FocusState<FocusField?>.Binding
    let amountField: FocusField
    let fiatField: FocusField
    let amountIdentifier: String?
    let tokenIdentifier: String?
    let fiatIdentifier: String?
    let onSelectToken: (() -> Void)?

    public init(
        token: Token?,
        amountDecimals: Int,
        amountString: Binding<String>,
        fiatAmountString: Binding<String>,
        coinPrice: CoinPrice?,
        currency: Currency,
        focusedField: FocusState<FocusField?>.Binding,
        amountField: FocusField,
        fiatField: FocusField,
        amountIdentifier: String? = nil,
        tokenIdentifier: String? = nil,
        fiatIdentifier: String? = nil,
        onSelectToken: (() -> Void)? = nil
    ) {
        self.token = token
        self.amountDecimals = amountDecimals
        _amountString = amountString
        _fiatAmountString = fiatAmountString
        self.coinPrice = coinPrice
        self.currency = currency
        self.focusedField = focusedField
        self.amountField = amountField
        self.fiatField = fiatField
        self.amountIdentifier = amountIdentifier
        self.tokenIdentifier = tokenIdentifier
        self.fiatIdentifier = fiatIdentifier
        self.onSelectToken = onSelectToken
    }

    public var body: some View {
        AmountBoxLayout(amountContentWidth: AmountInputStyle.contentWidth(amount: amountString, fiatWidth: fiatWidth)) {
            let selector = TokenSelectorButton(token: token, action: onSelectToken)

            if let tokenIdentifier {
                selector.accessibilityIdentifier(tokenIdentifier)
            } else {
                selector
            }

            VStack(alignment: .trailing, spacing: 0) {
                amountRow()

                if token != nil {
                    if coinPrice != nil {
                        fiatRow()
                    } else {
                        FiatUnavailableView(currencySymbol: currency.symbol, identifier: fiatIdentifier)
                    }
                } else {
                    ThemeText("\(currency.symbol)0", style: .body, colorStyle: .andy)
                        .frame(height: AmountInputStyle.fiatRowHeight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// The width of the fiat row as drawn below, for the width the amount column needs
    private var fiatWidth: CGFloat {
        guard token != nil else {
            return AmountInputStyle.textWidth("\(currency.symbol)0", font: .body)
        }

        guard coinPrice != nil else {
            return FiatUnavailableView.contentWidth(currencySymbol: currency.symbol)
        }

        // the symbol and the editable field (its "0" prompt when empty) side by side, with room for the caret
        return AmountInputStyle.textWidth(currency.symbol, font: .body)
            + AmountInputStyle.textWidth(fiatAmountString.isEmpty ? "0" : fiatAmountString, font: .body)
            + AmountInputStyle.caretAllowance
    }

    private func amountRow() -> some View {
        ValidatedAmountInput(text: $amountString, maxDecimals: amountDecimals) { text in
            // A focused TextField does not apply a new `.font` until editing ends, so the field keeps the largest
            // step and a smaller step is drawn by scaling it: laid out 1/scale as wide and scaled down to the row from
            // its trailing edge. A transform reaches the field on every keystroke, focused or not.
            // The scale is read from the width this layout pass gives the row, never from a width stored earlier.
            GeometryReader { proxy in
                let width = proxy.size.width
                let scale = AmountInputStyle.amountScale(text: text.wrappedValue, width: width)

                amountTextField(text: text)
                    .frame(width: width / scale, height: AmountInputStyle.amountRowHeight)
                    .scaleEffect(scale, anchor: .trailing)
                    // a fixed frame of the row's width: the wider unscaled field overflows its leading side, which
                    // the scale brings back inside, and never widens the row
                    .frame(width: width, height: proxy.size.height, alignment: .trailing)
            }
            .frame(height: AmountInputStyle.amountRowHeight)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            focusedField.wrappedValue = amountField
        }
    }

    @ViewBuilder private func amountTextField(text: Binding<String>) -> some View {
        let field = TextField("", text: text, prompt: Text("0").foregroundColor(.themeGray))
            .multilineTextAlignment(.trailing)
            .foregroundColor(.themeLeah)
            .font(AmountInputStyle.amountFieldFont)
            .tint(.themeInputFieldTintColor)
            .keyboardType(.decimalPad)
            .focused(focusedField, equals: amountField)

        if let amountIdentifier {
            field.accessibilityIdentifier(amountIdentifier)
        } else {
            field
        }
    }

    private func fiatRow() -> some View {
        ValidatedAmountInput(text: $fiatAmountString, maxDecimals: AmountInputValidator.fiatMaxDecimals) { text in
            HStack(spacing: 0) {
                ThemeText(currency.symbol, style: .body, colorStyle: text.wrappedValue.isEmpty ? .andy : .secondary)

                let field = TextField("", text: text, prompt: Text("0").foregroundColor(.themeAndy))
                    .fixedSize(horizontal: true, vertical: false)
                    .multilineTextAlignment(.trailing)
                    .foregroundColor(.themeGray)
                    .font(.themeBody)
                    .tint(.themeInputFieldTintColor)
                    .keyboardType(.decimalPad)
                    .focused(focusedField, equals: fiatField)
                    .frame(height: AmountInputStyle.fiatRowHeight)

                if let fiatIdentifier {
                    field.accessibilityIdentifier(fiatIdentifier)
                } else {
                    field
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .onTapGesture {
            focusedField.wrappedValue = fiatField
        }
    }
}

/// Sizes shared by the amount boxes of Swap and Send.
enum AmountInputStyle {
    static let amountRowHeight: CGFloat = 33
    /// room kept beside the amount for the caret
    static let caretAllowance: CGFloat = .margin4
    static let fiatRowHeight: CGFloat = 22

    /// The amount font steps down when the value does not fit on one line: Headline 1 at 20, then 18, then 16 pt.
    static let amountFonts: [UIFont] = [20, 18, 16].map { UIFont.headline1.withSize($0) }

    /// The smallest amount step relative to the largest, the lower bound for texts that scale instead of stepping
    /// (also used by the token selector's coin code and the balance text, so both shrink no further than the amount).
    static let minimumScaleFactor: CGFloat = {
        guard let first = amountFonts.first, let last = amountFonts.last else {
            return 1
        }

        return last.pointSize / first.pointSize
    }()

    /// The amount field's own font, the largest step; the smaller steps are drawn by scaling it (see `amountScale`).
    static let amountFieldFont = Font(amountFonts[0] as CTFont)

    /// The scale that draws the field's font at the step chosen for `text` in `width`.
    static func amountScale(text: String, width: CGFloat) -> CGFloat {
        amountFont(text: text, width: width).pointSize / amountFonts[0].pointSize
    }

    /// The first step whose rendering of `text` fits `width` with room for the caret, else the smallest (the field then scrolls).
    static func amountFont(text: String, width: CGFloat) -> UIFont {
        guard width > 0, !text.isEmpty else {
            return amountFonts[0]
        }

        let availableWidth = width - caretAllowance

        let font = amountFonts.first { font in
            textWidth(text, font: font) <= availableWidth
        }

        return font ?? amountFonts[amountFonts.count - 1]
    }

    /// The width the amount column needs to show its content at the largest step: the amount field (its "0" prompt
    /// when empty) with the caret allowance, or the fiat line under it, whichever is wider. Read from the strings
    /// alone, never from the laid-out width, so the split it decides cannot feed back into itself.
    static func contentWidth(amount: String, fiatWidth: CGFloat) -> CGFloat {
        max(textWidth(amount.isEmpty ? "0" : amount, font: amountFonts[0]) + caretAllowance, fiatWidth)
    }

    /// The rendered width of `text`, rounded up to whole points so a sum of parts never falls short of the drawing
    static func textWidth(_ text: String, font: UIFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

/// The amount box row: the token selector and the amount column beside it.
///
/// The selector gets its ideal width while the amount column still has `amountContentWidth` (its content at the
/// largest step). When the amount needs more, the selector gives space back, but never below half of the row: from
/// then on the amount column keeps at least half, the coin code shrinks and truncates, and the amount steps down.
///
/// The split depends only on `amountContentWidth`, which comes from the strings, never from the laid-out width or the
/// amount's scale, so one layout pass decides it and a re-measure of the column cannot change it.
struct AmountBoxLayout: Layout {
    let amountContentWidth: CGFloat
    var spacing: CGFloat = .margin8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let sizes = sizes(width: proposal.width, height: proposal.height, subviews: subviews)
        let naturalWidth = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, sizes.count - 1))

        return CGSize(width: proposal.width ?? naturalWidth, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let sizes = sizes(width: bounds.width, height: bounds.height, subviews: subviews)
        var x = bounds.minX

        for (subview, size) in zip(subviews, sizes) {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
            x += size.width + spacing
        }
    }

    /// The selector is offered `min(ideal, max(half, available - amountContentWidth))`; the amount column gets the rest.
    private func sizes(width: CGFloat?, height: CGFloat?, subviews: Subviews) -> [CGSize] {
        guard subviews.count == 2, let width else {
            return subviews.map { $0.sizeThatFits(.unspecified) }
        }

        let available = max(0, width - spacing)
        let selectorIdealWidth = subviews[0].sizeThatFits(.unspecified).width
        let selectorMaxWidth = max(available / 2, available - amountContentWidth)
        let selector = subviews[0].sizeThatFits(ProposedViewSize(width: min(selectorIdealWidth, selectorMaxWidth), height: height))
        let amount = subviews[1].sizeThatFits(ProposedViewSize(width: max(0, available - selector.width), height: height))

        return [selector, amount]
    }
}
