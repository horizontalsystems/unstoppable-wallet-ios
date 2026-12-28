import MarketKit
import SwiftUI
import WalletCore
import WalletThorChain

/// The screens opened from the Bonding page.
enum ThorChainBondRoute: Hashable {
    /// `nodeAddress` nil lets the user enter one; `amount` is what the form opens with.
    case form(action: ThorChainBondAction, nodeAddress: String?, amount: Decimal?)
    case nodes
    case node(nodeAddress: String)
    case whitelistRequest(nodeAddress: String)
    case confirmation(Confirmation)

    /// Compared by `id`: each confirmation is a screen of its own.
    struct Confirmation: Hashable {
        let id = UUID()
        let sendData: SendData
        let title: String
        /// Closes the whole of Bonding after the send, or else goes back to its first page.
        let closesBonding: Bool

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.id == rhs.id
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }
}

enum ThorChainBondFormat {
    /// An operator's fee, in the user's number format.
    static func percent(_ value: Decimal) -> String {
        ValueFormatter.instance.format(percentValue: value, signType: .never) ?? "\(value)%"
    }

    static func amount(_ value: Decimal, token: Token) -> String {
        WalletInfoView.ValueFormatStyle.fullAmount(AppValue(token: token, value: value)).formatted
    }
}

enum ThorChainBondLoadState {
    case loading
    case loaded
    case failed
}

/// A label and its value.
struct ThorChainBondInfoRow: View {
    let title: String
    let value: String
    let valueIdentifier: String

    var body: some View {
        VStack(spacing: 0) {
            Cell(
                style: .secondary,
                middle: {
                    MiddleTextIcon(text: title)
                },
                right: {
                    RightTextIcon(text: ComponentText(text: value, colorStyle: .primary))
                        .accessibilityIdentifier(valueIdentifier)
                }
            )

            HorizontalDivider()
        }
    }
}

/// A page of section cards on the gray background, under a line on what the page is about.
struct ThorChainBondList<Content: View>: View {
    let description: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        ThemeList(bottomSpacing: .margin32) {
            ThemeText(description, style: .subhead, colorStyle: .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: .margin12, leading: .margin32, bottom: .margin24, trailing: .margin32))
                .bondListRow()

            content()
        }
        .scrollContentBackground(.hidden)
    }
}

struct ThorChainBondNote: View {
    let text: String

    var body: some View {
        ThemeText(text, style: .subhead)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, .margin16)
            .padding(.vertical, .margin12)
    }
}

/// The content of a page that loads: a spinner, the reason it did not load with a retry, or the page.
struct ThorChainBondLoadView<Content: View>: View {
    let state: ThorChainBondLoadState
    let errorText: String
    let retryIdentifier: String
    let onRetry: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch state {
        case .loading:
            LoaderIcon()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            PlaceholderViewNew(icon: "sync_error", subtitle: errorText) {
                ThemeButton(text: "button.retry".localized, style: .secondary, size: .small, action: onRetry)
                    .accessibilityIdentifier(retryIdentifier)
            }
        case .loaded:
            content()
        }
    }
}

extension View {
    /// A list row that is part of a section's card, as `ListSection` draws one. Rows of their own keep the list lazy and
    /// can be swiped, which the rows of a `ListSection` cannot.
    func bondCardRow(first: Bool, last: Bool) -> some View {
        VStack(spacing: 0) {
            self

            if !last {
                HorizontalDivider()
            }
        }
        .background(Color.themeLawrence)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: first ? .cornerRadius16 : 0,
                bottomLeadingRadius: last ? .cornerRadius16 : 0,
                bottomTrailingRadius: last ? .cornerRadius16 : 0,
                topTrailingRadius: first ? .cornerRadius16 : 0,
                style: .continuous
            )
        )
        .padding(.horizontal, .margin16)
        .bondListRow()
    }

    func bondListRow() -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
    }
}
