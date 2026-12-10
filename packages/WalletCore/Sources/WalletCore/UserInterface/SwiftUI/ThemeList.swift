import SwiftUI
import UIKit

let THEME_LIST_TOP_VIEW_ID = "theme_list_top_view_id"

public struct ThemeList<Content: View>: View {
    private let content: () -> Content
    private let bottomSpacing: CGFloat?

    public init(bottomSpacing: CGFloat? = nil, @ViewBuilder _ content: @escaping () -> Content) {
        self.bottomSpacing = bottomSpacing
        self.content = content
    }

    init<Item: Hashable, ItemContent: View>(
        _ items: [Item],
        bottomSpacing: CGFloat? = nil,
        onMove: ((IndexSet, Int) -> Void)? = nil,
        showsTopDivider: Bool = true,
        @ViewBuilder itemContent: @escaping (Item) -> ItemContent
    ) where Content == ListForEach<ItemContent, Item> {
        self.bottomSpacing = bottomSpacing

        content = {
            ListForEach(items, onMove: onMove, showsTopDivider: showsTopDivider, itemContent: itemContent)
        }
    }

    public var body: some View {
        if #available(iOS 17.0, *) {
            list().listSectionSpacing(.custom(0))
        } else {
            list()
        }
    }

    private func list() -> some View {
        List {
            Color.clear
                .id(THEME_LIST_TOP_VIEW_ID)
                .frame(height: 0)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)

            content()

            if let bottomSpacing {
                Spacer()
                    .frame(height: bottomSpacing)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .themeListStyle(.lawrence)
    }
}

public struct ThemeListSectionHeader: View {
    private let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        ThemeText(text, style: .subheadSB, colorStyle: .andy)
            .padding(EdgeInsets(top: .margin24, leading: .margin16, bottom: .margin12, trailing: .margin16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowInsets(EdgeInsets())
            .background(Color.themeLawrence)
    }
}

public struct ListForEach<Content: View, Item: Hashable>: View {
    private let items: [Item]
    private let onMove: ((IndexSet, Int) -> Void)?
    private let showsTopDivider: Bool
    private let itemContent: (Item) -> Content

    public init(_ items: [Item], onMove: ((IndexSet, Int) -> Void)? = nil, showsTopDivider: Bool = true, @ViewBuilder itemContent: @escaping (Item) -> Content) {
        self.items = items
        self.onMove = onMove
        self.showsTopDivider = showsTopDivider
        self.itemContent = itemContent
    }

    public var body: some View {
        ForEach(items, id: \.self) { item in
            view(item)
        }
        .onMove(perform: onMove)
    }

    private func view(_ item: Item) -> some View {
        VStack(spacing: 0) {
            if showsTopDivider, items.first == item {
                HorizontalDivider()
            }

            itemContent(item)

            HorizontalDivider()
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }
}

struct ListForEachIdentifiable<Content: View, Item: Identifiable>: View {
    private let items: [Item]
    private let onMove: ((IndexSet, Int) -> Void)?
    private let showsTopDivider: Bool
    private let itemContent: (Item) -> Content

    init(_ items: [Item], onMove: ((IndexSet, Int) -> Void)? = nil, showsTopDivider: Bool = true, @ViewBuilder itemContent: @escaping (Item) -> Content) {
        self.items = items
        self.onMove = onMove
        self.showsTopDivider = showsTopDivider
        self.itemContent = itemContent
    }

    var body: some View {
        ForEach(items) { item in
            view(item)
        }
        .onMove(perform: onMove)
    }

    private func view(_ item: Item) -> some View {
        VStack(spacing: 0) {
            if showsTopDivider, items.first?.id == item.id {
                HorizontalDivider()
            }

            itemContent(item)

            HorizontalDivider()
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }
}
