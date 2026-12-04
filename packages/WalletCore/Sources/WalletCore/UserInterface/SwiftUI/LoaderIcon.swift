import SwiftUI

/// The design system's "icon / animated / loader": `.iconSize24` (default) for a loader standing alone in a screen
/// or sheet, `.iconSize20` for a loader in a row next to subhead text or 20 pt icons.
public struct LoaderIcon: View {
    /// the ring's outer diameter to the icon box: 20 of 24 in Figma "icon / animated / loader" (node 2628:58356)
    private static let ringDiameter: CGFloat = 20
    private static let iconBox: CGFloat = 24
    /// the track is `Andy` at 0.5 in Figma "icon / animated / loader" (node 2628:58356)
    private static let trackOpacity: Double = 0.5

    private let size: CGFloat
    private let colorStyle: ColorStyle

    public init(size: CGFloat = .iconSize24, colorStyle: ColorStyle = .brand) {
        self.size = size
        self.colorStyle = colorStyle
    }

    /// the Figma ratio rounded down to whole points: 20 in a 24 box, 16 in a 20 box
    private var ringSize: CGFloat {
        (size * Self.ringDiameter / Self.iconBox).rounded(.down)
    }

    public var body: some View {
        PendingLoaderRing(trackOpacity: Self.trackOpacity, arcColor: colorStyle.color)
            .frame(size: ringSize)
            .frame(size: size)
    }
}
