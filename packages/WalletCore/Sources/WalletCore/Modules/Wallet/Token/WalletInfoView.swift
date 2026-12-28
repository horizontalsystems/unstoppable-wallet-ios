import Foundation
import SwiftUI

public enum WalletInfoView {
    public static func infoView(title: String, value: ValueFormatStyle, action: (() -> Void)?) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: title, icon: "info_filled")
            },
            right: {
                RightTextIcon(
                    text: ComponentText(
                        text: value.formatted,
                        colorStyle: .primary
                    )
                )
            },
            action: action
        )
    }

    public static func infoView(title: String, info: InfoDescription, value: ValueFormatStyle) -> some View {
        infoView(title: title, value: value, action: {
            Coordinator.shared.present(info: info)
        })
    }

    public enum ValueFormatStyle {
        case hiddenAmount
        case fullAmount(AppValue)
        /// the amount has not been read yet
        case unknown

        public var formatted: String {
            switch self {
            case .hiddenAmount: return BalanceHiddenManager.placeholder
            case .unknown: return .placeholder
            case let .fullAmount(appValue):
                return ValueFormatter.instance.formatFull(value: appValue.value, decimalCount: appValue.decimals ?? 8, symbol: appValue.code) ?? .placeholder
            }
        }
    }
}
