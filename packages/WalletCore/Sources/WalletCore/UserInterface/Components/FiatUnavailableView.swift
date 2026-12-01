import SwiftUI
import UIKit

/// The fiat row of an amount box whose token has no fiat rate: `$ n/a`, replaced in place by "rate unavailable"
/// for about two seconds after a tap. Trailing-aligned in the row's fixed height, so nothing around it moves.
struct FiatUnavailableView: View {
    private static let hintDuration: Duration = .seconds(2)
    private static let hintAnimation: Animation = .easeInOut

    let currencySymbol: String
    var identifier: String?

    @State private var hintShown = false
    /// bumped on every tap, so a tap during the hint restarts its timer
    @State private var hintTrigger = 0

    var body: some View {
        let grouped = content
            .accessibilityElement(children: .combine)

        if let identifier {
            grouped.accessibilityIdentifier(identifier)
        } else {
            grouped
        }
    }

    static let textStyle: TextStyle = .body
    /// the UIKit twin of `textStyle`, for measuring
    private static let measuringFont: UIFont = .body

    static var hintText: String {
        "swap.rate_unavailable".localized
    }

    /// The `$ n/a` text
    static func text(currencySymbol: String) -> String {
        "\(currencySymbol) \("n/a".localized)"
    }

    /// The width the row needs to draw either of its texts in full: the amount box reserves it for its column
    static func contentWidth(currencySymbol: String) -> CGFloat {
        max(
            AmountInputStyle.textWidth(text(currencySymbol: currencySymbol), font: measuringFont),
            AmountInputStyle.textWidth(hintText, font: measuringFont)
        )
    }

    private var content: some View {
        ZStack(alignment: .trailing) {
            ThemeText(Self.text(currencySymbol: currencySymbol), style: Self.textStyle, colorStyle: .andy)
                .lineLimit(1)
                .opacity(hintShown ? 0 : 1)

            ThemeText(Self.hintText, style: Self.textStyle, colorStyle: .warning)
                .lineLimit(1)
                .opacity(hintShown ? 1 : 0)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(height: AmountInputStyle.fiatRowHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(Self.hintAnimation) {
                hintShown = true
            }
            hintTrigger += 1
        }
        .task(id: hintTrigger) {
            guard hintShown else {
                return
            }

            try? await Task.sleep(for: Self.hintDuration)

            if !Task.isCancelled {
                withAnimation(Self.hintAnimation) {
                    hintShown = false
                }
            }
        }
    }
}
