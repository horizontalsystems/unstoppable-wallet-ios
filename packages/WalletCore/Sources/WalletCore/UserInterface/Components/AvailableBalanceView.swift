import Foundation
import MarketKit
import SwiftUI

/// The balance row above an amount box: the wallet icon with the balance (or, with `title`, a plain title), and the
/// percent / MAX chips, replaced by Clear once an amount is entered.
public struct AvailableBalanceView: View {
    /// nil when the balance is unavailable
    let balance: Decimal?
    let token: Token?
    let maxEnabled: Bool
    let amountEntered: Bool
    /// called with 25 / 50 / 75 for the percent chips and with 100 for MAX
    let onSelect: (Int) -> Void
    let onClear: () -> Void
    let percents: [Int]
    let showsMax: Bool
    /// replaces the wallet icon and the balance, for a form whose amount is not spent from a balance
    let title: String?
    let identifiers: Identifiers

    public init(
        balance: Decimal?,
        token: Token?,
        maxEnabled: Bool,
        amountEntered: Bool,
        onSelect: @escaping (Int) -> Void,
        onClear: @escaping () -> Void,
        percents: [Int] = [25, 50, 75],
        showsMax: Bool = true,
        title: String? = nil,
        identifiers: Identifiers = Identifiers()
    ) {
        self.balance = balance
        self.token = token
        self.maxEnabled = maxEnabled
        self.amountEntered = amountEntered
        self.onSelect = onSelect
        self.onClear = onClear
        self.percents = percents
        self.showsMax = showsMax
        self.title = title
        self.identifiers = identifiers
    }

    public var body: some View {
        HStack(spacing: .margin8) {
            leading()
                .accessibilityElement(children: .combine)
                .applyIdentifier(identifiers.balance)

            Spacer(minLength: 0)

            controls()
                .fixedSize()
                .layoutPriority(1)
        }
    }

    @ViewBuilder private func leading() -> some View {
        if let title {
            ThemeText(title, style: .subhead, colorStyle: .secondary)
                .lineLimit(1)
                // the height of the wallet icon, so the row does not change height between the two forms
                .frame(minHeight: .iconSize20)
        } else {
            HStack(spacing: .margin6) {
                ThemeImage("wallet", size: .iconSize20, colorStyle: .secondary)

                ThemeText(formattedValue ?? "------", style: .captionSB, colorStyle: .secondary)
                    .lineLimit(1)
                    // shrinks first; digits are hidden in the middle only when that is not enough
                    .minimumScaleFactor(AmountInputStyle.minimumScaleFactor)
                    .truncationMode(.middle)
            }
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

public extension AvailableBalanceView {
    struct Identifiers {
        let balance: String?
        let percent: ((Int) -> String)?
        let max: String?
        let clear: String?

        public init(balance: String? = nil, percent: ((Int) -> String)? = nil, max: String? = nil, clear: String? = nil) {
            self.balance = balance
            self.percent = percent
            self.max = max
            self.clear = clear
        }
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
