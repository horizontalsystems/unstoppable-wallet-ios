import Kingfisher
import MarketKit
import SwiftUI

struct BalanceCoinIconView: View {
    let token: Token
    let state: AdapterState
    let isReachable: Bool
    let onTapFailed: () -> Void

    private let size: CGFloat = .iconSize40
    /// the coin's opacity in Figma "Cell / Left / Token Container" `State=Syncing` and `State=Failed` (node 27971:12288)
    private let dimmedOpacity: Double = 0.3

    var body: some View {
        Group {
            if !isReachable {
                // show standard icon when noInternet
                coinIconView()
            } else {
                switch state {
                case .notSynced:
                    failedIconView()
                default:
                    coinIconView()
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(TestTags.balanceItemSync(token.coin.code, syncName))
    }

    private var syncName: String {
        if isReachable, state.isNotSynced {
            return "failed"
        }

        if state.syncing {
            return "syncing"
        }

        return "synced"
    }

    private func coinIconView() -> some View {
        CoinIconView(token: token, size: size, iconOpacity: state.syncing ? dimmedOpacity : 1, iconOverlay: syncOverlay)
    }

    /// the coin without its network badge, with the error badge in the badge slot over an octagonal cut-out
    private func failedIconView() -> some View {
        let cutoutSize = IconView.BadgeSlot.cutoutSize(iconSize: size)
        let cutoutOffset = IconView.BadgeSlot.cutoutOffset(iconSize: size)
        let contentSize = IconView.BadgeSlot.contentSize(iconSize: size)
        let contentOffset = IconView.BadgeSlot.contentOffset(iconSize: size)

        return CoinIconView(coin: token.coin, placeholderImage: "placeholder_circle", size: size, iconOpacity: dimmedOpacity)
            .mask(alignment: .bottomTrailing) {
                ZStack(alignment: .bottomTrailing) {
                    Rectangle()
                        .padding(-size) // extend beyond icon bounds so the badge overflow is not clipped
                    SyncFailedBadgeShape()
                        .frame(size: cutoutSize)
                        .offset(x: cutoutOffset, y: cutoutOffset)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .overlay(alignment: .bottomTrailing) {
                ThemeImage("sync_failed_badge", size: contentSize, colorStyle: .red)
                    .offset(x: contentOffset, y: contentOffset)
            }
            .onTapGesture(perform: onTapFailed)
    }

    /// the indeterminate ring of Figma "loader pending gradient", flush with the coin's edge
    private var ring: some View {
        PendingLoaderRing().frame(size: size)
    }

    private var syncOverlay: AnyView? {
        switch state {
        case .connecting:
            return AnyView(ring)
        case let .syncing(progress, _, _), let .customSyncing(_, _, progress):
            return AnyView(
                ZStack(alignment: .center) {
                    ring

                    if let progress {
                        ThemeText(progress.description + "%", style: .captionSB, colorStyle: .primary)
                    }
                }
            )
        default:
            return nil
        }
    }
}

/// The failed sync badge's backing: a solid octagon filling its rect, cut out of the coin behind the badge
private struct SyncFailedBadgeShape: Shape {
    /// the corner cut to the side: 4.5 of 16 in Figma "chain badge" of `State=Failed` (node 27971:53754)
    private static let cornerRatio: CGFloat = 4.5 / 16

    func path(in rect: CGRect) -> Path {
        let cutX = rect.width * Self.cornerRatio
        let cutY = rect.height * Self.cornerRatio

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + cutX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - cutX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cutY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cutY))
        path.addLine(to: CGPoint(x: rect.maxX - cutX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + cutX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cutY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cutY))
        path.closeSubpath()
        return path
    }
}

public struct CoinIconView: View {
    let coin: Coin?
    let placeholderImage: String?
    let maskImageUrl: String?
    let size: CGFloat
    let iconOpacity: Double
    let iconOverlay: AnyView?

    public init(coin: Coin?, placeholderImage: String? = nil, maskImageUrl: String? = nil, size: CGFloat = 40, iconOpacity: Double = 1, iconOverlay: AnyView? = nil) {
        self.coin = coin
        self.placeholderImage = placeholderImage
        self.maskImageUrl = maskImageUrl
        self.size = size
        self.iconOpacity = iconOpacity
        self.iconOverlay = iconOverlay
    }

    public init(token: Token?, size: CGFloat = 40, iconOpacity: Double = 1, iconOverlay: AnyView? = nil) {
        coin = token?.coin
        placeholderImage = "placeholder_circle"
        maskImageUrl = token?.maskImageUrl
        self.size = size
        self.iconOpacity = iconOpacity
        self.iconOverlay = iconOverlay
    }

    public var body: some View {
        IconView(url: coin?.imageUrl, alternativeUrl: coin?.image, placeholderImage: placeholderImage, maskImageUrl: maskImageUrl, type: .circle, size: size, iconOpacity: iconOpacity, iconOverlay: iconOverlay)
    }
}

public struct IconView: View {
    let url: String?
    let alternativeUrl: String?
    let placeholderImage: String?
    let maskImageUrl: String?
    let type: IconType
    let size: CGFloat
    let iconOpacity: Double
    let iconOverlay: AnyView?

    public init(url: String?, alternativeUrl: String? = nil, placeholderImage: String? = nil, maskImageUrl: String? = nil, type: IconType = .circle, size: CGFloat = 40, iconOpacity: Double = 1, iconOverlay: AnyView? = nil) {
        self.url = url
        self.alternativeUrl = alternativeUrl
        self.placeholderImage = placeholderImage
        self.maskImageUrl = maskImageUrl
        self.type = type
        self.size = size
        self.iconOpacity = iconOpacity
        self.iconOverlay = iconOverlay
    }

    public var body: some View {
        if let alternativeUrl, let alternativeURL = URL(string: alternativeUrl) {
            if ImageCache.default.isCached(forKey: alternativeUrl) {
                icon(url: alternativeURL)

            } else {
                icon(url: url.flatMap { URL(string: $0) }, alternativeSources: [.network(alternativeURL)])
            }
        } else {
            icon(url: url.flatMap { URL(string: $0) })
        }
    }

    @ViewBuilder private func icon(url: URL?, alternativeSources: [Source]? = nil) -> some View {
        let base = rawIcon(url: url, alternativeSources: alternativeSources)
            .opacity(iconOpacity)
            .overlay {
                if let iconOverlay {
                    iconOverlay
                }
            }

        if let maskImageUrl {
            base
                .mask(alignment: .bottomTrailing) {
                    ZStack(alignment: .bottomTrailing) {
                        Rectangle()
                            .padding(-size) // extend beyond icon bounds so oversized overlays are not clipped
                        RoundedRectangle(cornerRadius: size * 6 / 40)
                            .frame(size: BadgeSlot.cutoutSize(iconSize: size))
                            .offset(x: BadgeSlot.cutoutOffset(iconSize: size), y: BadgeSlot.cutoutOffset(iconSize: size))
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
                .overlay(alignment: .bottomTrailing) {
                    KFImage.url(URL(string: maskImageUrl))
                        .placeholder { RoundedRectangle(cornerRadius: size * 5 / 40).fill(Color.themeBlade) }
                        .resizable()
                        .frame(size: BadgeSlot.contentSize(iconSize: size))
                        .clipShape(RoundedRectangle(cornerRadius: size * 5 / 40))
                        .offset(x: BadgeSlot.contentOffset(iconSize: size), y: BadgeSlot.contentOffset(iconSize: size))
                }
        } else {
            base
        }
    }

    private func rawIcon(url: URL?, alternativeSources: [Source]? = nil) -> some View {
        KFImage.url(url)
            .alternativeSources(alternativeSources)
            .resizable()
            .placeholder {
                if let placeholderImage, UIImage(named: placeholderImage) != nil {
                    Image(placeholderImage)
                        .resizable()
                        .frame(width: size, height: size)
                } else {
                    type
                        .fill(Color.themeBlade)
                        .frame(width: size, height: size)
                }
            }
            .clipShape(type)
            .frame(width: size, height: size)
    }

    public enum IconType: Shape {
        case circle
        case squircle

        public func path(in rect: CGRect) -> Path {
            switch self {
            case .circle:
                return Circle().path(in: rect)
            case .squircle:
                return RoundedRectangle(cornerRadius: .cornerRadius4, style: .continuous).path(in: rect)
            }
        }
    }
}

extension IconView {
    /// The badge slot at the coin's bottom-trailing corner, from Figma "Cell / Left / Token Container" (node 27971:12288):
    /// an 18 pt cut-out at (25, 25) and a 16 pt badge at (26, 26) on a 40 pt coin, both overflowing it
    enum BadgeSlot {
        static func cutoutSize(iconSize: CGFloat) -> CGFloat {
            iconSize * 18 / 40
        }

        static func cutoutOffset(iconSize: CGFloat) -> CGFloat {
            iconSize * 3 / 40
        }

        static func contentSize(iconSize: CGFloat) -> CGFloat {
            iconSize * 16 / 40
        }

        static func contentOffset(iconSize: CGFloat) -> CGFloat {
            iconSize * 2 / 40
        }
    }
}
