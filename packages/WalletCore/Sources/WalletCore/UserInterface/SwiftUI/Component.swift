import MarketKit
import SwiftUI

public struct ComponentText: CustomStringConvertible {
    let text: String
    var colorStyle: ColorStyle?
    var dimmed: Bool = false

    public init(text: String, colorStyle: ColorStyle? = nil, dimmed: Bool = false) {
        self.text = text
        self.colorStyle = colorStyle
        self.dimmed = dimmed
    }

    public var description: String {
        text
    }
}

public struct AttibutedComponentText: CustomStringConvertible {
    let text: AttributedString

    public init(text: AttributedString) {
        self.text = text
    }

    public var description: String {
        text.description
    }
}

struct ComponentBadge: CustomStringConvertible {
    let text: String
    var change: Int?
    var mode: BadgeViewNew.Mode?
    var colorStyle: ColorStyle?
    var onTap: (() -> Void)?

    init(text: String, change: Int? = nil, mode: BadgeViewNew.Mode? = nil, colorStyle: ColorStyle? = nil, onTap: (() -> Void)? = nil) {
        self.text = text
        self.change = change
        self.mode = mode
        self.colorStyle = colorStyle
        self.onTap = onTap
    }

    var description: String {
        text
    }
}

extension Text {
    init(componentText: ComponentText) {
        self.init(componentText.text)
    }
}

public enum ComponentImage: CustomStringConvertible {
    case icon(name: String, size: CGSize?, colorStyle: ColorStyle?)
    case image(name: String, contentMode: ContentMode, size: CGSize?)
    case remote(url: String, placeholder: String?, size: CGSize?)
    case coin(coin: Coin, placeholder: String?, size: CGSize?)

    public init(_ name: String, colorStyle: ColorStyle? = nil) {
        self = .icon(name: name, size: nil, colorStyle: colorStyle)
    }

    init(_ name: String, size: CGFloat, colorStyle: ColorStyle? = nil) {
        self = .icon(name: name, size: CGSize(width: size, height: size), colorStyle: colorStyle)
    }

    init(_ name: String, size: CGSize, colorStyle: ColorStyle? = nil) {
        self = .icon(name: name, size: size, colorStyle: colorStyle)
    }

    init(image: String, contentMode: ContentMode = .fill, size: CGSize? = nil) {
        self = .image(name: image, contentMode: contentMode, size: size)
    }

    init(url: String, placeholder: String? = nil, size: CGSize? = nil) {
        self = .remote(url: url, placeholder: placeholder, size: size)
    }

    init(coin: Coin, placeholder: String? = nil, size: CGSize? = nil) {
        self = .coin(coin: coin, placeholder: placeholder, size: size)
    }

    public var description: String {
        switch self {
        case let .icon(name, _, _): return name
        case let .image(name, _, _): return name
        case let .remote(url, _, _): return url
        case let .coin(coin, _, _): return coin.code
        }
    }
}

extension CustomStringConvertible {
    func styled(_ colorStyle: ColorStyle, forced: Bool = false) -> CustomStringConvertible {
        switch self {
        case let component as ComponentText:
            if component.colorStyle == nil || forced {
                return ComponentText(text: component.text, colorStyle: colorStyle, dimmed: component.dimmed)
            }

        case let component as String:
            return ComponentText(text: component, colorStyle: colorStyle)

        case let component as ComponentBadge:
            if component.colorStyle == nil || forced {
                return ComponentBadge(text: component.text, change: component.change, mode: component.mode, colorStyle: colorStyle)
            }

        case let .icon(name, size, style) as ComponentImage:
            if style == nil || forced {
                return ComponentImage.icon(name: name, size: size, colorStyle: colorStyle)
            }

        default: return self
        }

        return self
    }
}
