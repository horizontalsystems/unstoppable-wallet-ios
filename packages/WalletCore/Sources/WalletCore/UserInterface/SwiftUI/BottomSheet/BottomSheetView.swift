import Kingfisher
import SwiftUI

public enum BSModule {
    @ViewBuilder public static func view(for item: Item) -> some View {
        switch item {
        case let .title(showGrabber, icon, title, isPresented, showClose):
            BSTitleView(showGrabber: showGrabber, icon: icon, title: title, isPresented: isPresented, showClose: showClose)
        case let .imagedTitle(image, title, isPresented):
            BSTitleView(showGrabber: false, topImage: image, title: title, isPresented: isPresented)
        case let .title2(text):
            ThemeText(text, style: .body)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, .margin32)
                .padding(.top, .margin16)
        case let .subtitle(text):
            ThemeText(text, style: .subhead)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, .margin32)
                .padding(.bottom, .margin16)
        case let .subhead2(text):
            ThemeText(text, style: .subhead)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, .margin32)
                .padding(.top, .margin16)
                .padding(.bottom, .margin24)
        case let .text(text):
            ThemeText(text, style: .body, colorStyle: .secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, .margin32)
                .padding(.vertical, .margin16)
        case let .footer(text):
            ThemeText(text, style: .subhead)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, .margin32)
                .padding(.top, .margin12)
                .padding(.bottom, .margin24)
        case let .highlightedDescription(text, type, style):
            AlertCardView(.init(text: text, type: type, style: style))
                .padding(.vertical, .margin16)
                .padding(.horizontal, .margin16)
        case let .list(items):
            listContainer {
                ForEach(items.indices, id: \.self) { index in
                    listView(item: items[index])
                }
            }
        case let .customList(views):
            listContainer(insets: .zero) {
                ForEach(views.indices, id: \.self) { index in
                    views[index]
                }
            }
        case let .custom(view):
            view
        case let .buttonGroup(group):
            ButtonGroupView(group: group)
        }
    }

    private static let listVerticalInsets = EdgeInsets(top: .margin8, leading: 0, bottom: .margin8, trailing: 0)

    private static func listContainer(insets: EdgeInsets = Self.listVerticalInsets, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .padding(insets)
        .clipShape(RoundedRectangle(cornerRadius: .cornerRadius16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: .cornerRadius16, style: .continuous)
                .stroke(Color.themeBlade, lineWidth: .heightOneDp)
        )
        .padding(.horizontal, .margin16)
        .padding(.top, .margin8)
    }

    private static func listView(item: ListItem) -> some View {
        Cell(
            style: .secondary,
            middle: {
                MiddleTextIcon(text: item.title).styled(item.title)
            },
            right: {
                RightTextIcon(text: item.value).styled(item.value)
            }
        )
    }
}

public extension BSModule {
    enum Item {
        case title(showGrabber: Bool, icon: CustomStringConvertible?, title: CustomStringConvertible, isPresented: Binding<Bool>?, showClose: Bool = false)
        case imagedTitle(image: CustomStringConvertible?, title: CustomStringConvertible?, isPresented: Binding<Bool>?)
        case title2(text: CustomStringConvertible)
        case subtitle(text: CustomStringConvertible)
        case subhead2(text: CustomStringConvertible)
        case text(text: CustomStringConvertible)
        case footer(text: CustomStringConvertible)
        case highlightedDescription(text: String, type: AlertCardView.CardType, style: AlertCardView.Style)
        case list(items: [ListItem])
        case customList(views: [AnyView])
        case custom(view: AnyView)
        case buttonGroup(ButtonGroupViewModel.ButtonGroup)

        public static func title(icon: CustomStringConvertible? = nil, title: CustomStringConvertible) -> Self {
            .title(showGrabber: true, icon: icon, title: title, isPresented: nil)
        }

        static func title(title: CustomStringConvertible, isPresented: Binding<Bool>) -> Self {
            .title(showGrabber: true, icon: nil, title: title, isPresented: isPresented, showClose: true)
        }

        static func error(text: String) -> Self {
            .highlightedDescription(text: text, type: .critical, style: .inline)
        }

        static func warning(text: String) -> Self {
            .highlightedDescription(text: text, type: .caution, style: .inline)
        }
    }

    struct ListItem {
        let title: CustomStringConvertible
        let value: CustomStringConvertible

        public init(title: CustomStringConvertible, value: CustomStringConvertible) {
            self.title = title
            self.value = value
        }
    }
}

public struct BottomSheetView: View {
    private let items: [BSModule.Item]
    private let id: String

    public init(items: [BSModule.Item], id: String = "ID") {
        self.items = items
        self.id = id
    }

    public var body: some View {
        ThemeView(style: .list) {
            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    BSModule.view(for: items[index])
                }
            }
        }
    }
}

public struct InfoDescription: Identifiable {
    public static var fee = InfoDescription(title: "fee_settings.network_fee".localized, description: "fee_settings.network_fee.info".localized)
    public static var swapTime = InfoDescription(
        title: "swap.swapped_time".localized,
        description: "swap.swapped_time.info".localized,
        icon: ComponentImage("clock", size: .iconSize72)
    )

    let title: String
    let description: String
    var icon: CustomStringConvertible = ThemeImage.book

    public var id: String {
        title + description
    }
}

public extension InfoDescription {
    init(title: String, description: String) {
        self.init(title: title, description: description, icon: ThemeImage.book)
    }
}
