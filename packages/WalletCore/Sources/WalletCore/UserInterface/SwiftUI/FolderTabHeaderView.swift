import SwiftUI

/// Horizontally scrollable tab header where the active tab is drawn as a folder tab that merges into the
/// content below. The header sits on a Tyler background and the content is expected to be Lawrence.
/// On selection the old tab's background fades out and the new one fades in, while each tab settles by 1 pt
/// (inactive tabs sit 1 pt lower).
struct FolderTabHeaderView: View {
    private let tabs: [Tab]

    @Binding var currentTabIndex: Int

    init(tabs: [Tab], currentTabIndex: Binding<Int>) {
        self.tabs = tabs
        _currentTabIndex = currentTabIndex
    }

    init<Item: Equatable>(items: [Item], currentItem: Binding<Item>, tab: (Item) -> Tab) {
        self.init(
            tabs: items.map(tab),
            currentTabIndex: Binding(
                get: {
                    items.firstIndex(of: currentItem.wrappedValue) ?? 0
                },
                set: { index in
                    if items.indices.contains(index) {
                        currentItem.wrappedValue = items[index]
                    }
                }
            )
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: -.margin4) {
                    ForEach(tabs.indices, id: \.self) { index in
                        tabItem(index: index)
                            .id(index)
                    }
                }
                .padding(.horizontal, .margin16)
            }
            .onChange(of: currentTabIndex) { _, index in
                withAnimation(FolderTab.fade) {
                    proxy.scrollTo(index, anchor: FolderTab.scrollAnchor)
                }
            }
            .onFirstAppear {
                proxy.scrollTo(currentTabIndex, anchor: FolderTab.scrollAnchor)
            }
        }
        .padding(.top, FolderTab.topInset)
        // resolves the header's geometry as one unit, like `FolderTabContentLayer`, so a parent relayout animated by
        // the keyboard cannot animate the tabs from stale frames
        .geometryGroup()
        .background(Color.themeTyler)
    }

    @ViewBuilder private func tabItem(index: Int) -> some View {
        let tab = tabs[index]
        let content = FolderButton(tab: tab, isActive: index == currentTabIndex)
            .onTapGesture {
                currentTabIndex = index
            }

        if let accessibilityIdentifier = tab.accessibilityIdentifier {
            content
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(accessibilityIdentifier)
        } else {
            content
        }
    }
}

extension FolderTabHeaderView {
    struct Tab {
        let title: String
        let icon: String?
        let accessibilityIdentifier: String?

        init(title: String, icon: String? = nil, accessibilityIdentifier: String? = nil) {
            self.title = title
            self.icon = icon
            self.accessibilityIdentifier = accessibilityIdentifier
        }
    }
}

private enum FolderTab {
    static let tabHeight: CGFloat = 43
    static let topInset: CGFloat = 9
    static let earWidth: CGFloat = 22
    static let inactiveOffset: CGFloat = 1
    /// Centers the tab horizontally and targets the content top vertically, so scrolling never moves the strip vertically
    static let scrollAnchor = UnitPoint(x: 0.5, y: 0)

    static let fade = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.22)
    static let shift = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.3)
}

/// One tab of the folder strip. Its width and layout do not depend on the state: the active tab only shows its
/// background and brighter content, and sits 1 pt higher than an inactive one.
private struct FolderButton: View {
    let tab: FolderTabHeaderView.Tab
    let isActive: Bool

    private var colorStyle: ColorStyle {
        isActive ? .primary : .secondary
    }

    var body: some View {
        HStack(spacing: .margin6) {
            if let icon = tab.icon {
                ThemeImage(icon, size: .iconSize16, colorStyle: colorStyle)
            }

            ThemeText(tab.title, style: .subheadSB, colorStyle: colorStyle)
        }
        .padding(.leading, .margin16)
        .padding(.trailing, .margin24)
        .frame(height: FolderTab.tabHeight)
        .background {
            FolderTabShape()
                .fill(Color.themeLawrence)
                .opacity(isActive ? 1 : 0)
        }
        .animation(FolderTab.fade, value: isActive)
        .offset(y: isActive ? 0 : FolderTab.inactiveOffset)
        .animation(FolderTab.shift, value: isActive)
        .contentShape(Rectangle())
    }
}

/// One rounded top-left corner, a straight top edge and a curved "ear" on the right that rolls into a straight slant
/// down to the bottom-right corner. The bottom edge is straight, so the tab merges into the content below.
private struct FolderTabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cornerRadius: CGFloat = .cornerRadius8
        let earX = rect.maxX - FolderTab.earWidth
        let scaleY = rect.height / FolderTab.tabHeight

        func ear(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: earX + x, y: rect.minY + y * scaleY)
        }

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cornerRadius))
        path.addArc(
            tangent1End: CGPoint(x: rect.minX, y: rect.minY),
            tangent2End: CGPoint(x: rect.minX + cornerRadius, y: rect.minY),
            radius: cornerRadius
        )
        path.addLine(to: ear(0.8905, 0))
        path.addCurve(to: ear(12.4488, 8.7744), control1: ear(6.2756, 0), control2: ear(11.0012, 3.5875))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
