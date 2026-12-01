import MarketKit
import SwiftUI

struct TokenSelectorButton: View {
    let token: Token?
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) {
                content
            }
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 16) {
            CoinIconView(token: token)

            HStack(spacing: 8) {
                if let token {
                    VStack(alignment: .leading, spacing: 5) {
                        // shrinks no further than the amount beside it (the shared 16 / 20 lower bound), then truncates
                        ThemeText(token.coin.code, style: .headline1)
                            .lineLimit(1)
                            .minimumScaleFactor(AmountInputStyle.minimumScaleFactor)
                            .truncationMode(.tail)

                        BadgeViewNew(token.fullBadge)
                            .lineLimit(1)
                    }
                } else {
                    ThemeText("token_selector.select".localized, style: .headline2, colorStyle: .brand)
                        .lineLimit(1)
                }

                if action != nil {
                    ThemeImage("arrow_s_down", size: .iconSize20, colorStyle: .primary)
                }
            }
        }
    }
}
