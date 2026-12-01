import Foundation
import MarketKit
import SwiftUI

/// The balance row above an amount box: the wallet icon with the balance, and the percent / MAX chips,
/// replaced by Clear once an amount is entered.
struct AvailableBalanceView: View {
    /// nil when the balance is unavailable
    let balance: Decimal?
    let token: Token?
    let maxEnabled: Bool
    let amountEntered: Bool
    /// called with 25 / 50 / 75 for the percent chips and with 100 for MAX
    let onSelect: (Int) -> Void
    let onClear: () -> Void
    var percents: [Int] = [25, 50, 75]
    var showsMax = true
    var identifiers = Identifiers()

    var body: some View {
        HStack(spacing: .margin8) {
            HStack(spacing: .margin6) {
                ThemeImage("wallet", size: .iconSize20, colorStyle: .secondary)

                ThemeText(formattedValue ?? "------", style: .caption, colorStyle: .secondary)
                    .lineLimit(1)
                    // shrinks first; digits are hidden in the middle only when that is not enough
                    .minimumScaleFactor(AmountInputStyle.minimumScaleFactor)
                    .truncationMode(.middle)
            }
            .accessibilityElement(children: .combine)
            .applyIdentifier(identifiers.balance)

            Spacer(minLength: 0)

            controls()
                .fixedSize()
                .layoutPriority(1)
        }
    }

    @ViewBuilder private func controls() -> some View {
        if amountEntered {
            chip(text: "send.balance.clear".localized, enabled: true, identifier: identifiers.clear) {
                onClear()
            }
        } else if !percents.isEmpty || showsMax {
            let enabled = (balance ?? 0) > 0

            HStack(spacing: .margin16) {
                ForEach(percents, id: \.self) { percent in
                    chip(text: "\(percent)%", enabled: enabled, identifier: identifiers.percent?(percent)) {
                        onSelect(percent)
                    }
                }

                if showsMax {
                    chip(text: "send.balance.max".localized, enabled: enabled && maxEnabled, identifier: identifiers.max) {
                        onSelect(100)
                    }
                }
            }
        }
    }

    private func chip(text: String, enabled: Bool, identifier: String?, action: @escaping () -> Void) -> some View {
        ThemeText(text, style: .captionSB, colorStyle: enabled ? .brand : .andy)
            .contentShape(Rectangle())
            .onTapGesture {
                if enabled {
                    action()
                }
            }
            // VoiceOver reads a chip as a button, and a disabled one as dimmed
            .accessibilityAddTraits(.isButton)
            .disabled(!enabled)
            .applyIdentifier(identifier)
    }

    private var formattedValue: String? {
        guard let balance, let token else {
            return nil
        }

        return AppValue(token: token, value: balance).formattedShort()
    }
}

extension AvailableBalanceView {
    struct Identifiers {
        var balance: String?
        var percent: ((Int) -> String)?
        var max: String?
        var clear: String?
    }
}

private extension View {
    @ViewBuilder func applyIdentifier(_ identifier: String?) -> some View {
        if let identifier {
            accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}
