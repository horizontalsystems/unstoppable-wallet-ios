import SwiftUI

public struct MultiText: View {
    var eyebrow: CustomStringConvertible?
    var eyebrowBadge: CustomStringConvertible?
    var title: CustomStringConvertible?
    var badge: CustomStringConvertible?
    var subtitleBadge: CustomStringConvertible?
    var subtitle: CustomStringConvertible?
    var subtitle2: CustomStringConvertible?
    var description: CustomStringConvertible?
    /// The most lines the title takes; nil leaves the limit to the environment
    var titleLineLimit: Int?

    public init(
        eyebrow: CustomStringConvertible? = nil,
        eyebrowBadge: CustomStringConvertible? = nil,
        title: CustomStringConvertible? = nil,
        badge: CustomStringConvertible? = nil,
        subtitleBadge: CustomStringConvertible? = nil,
        subtitle: CustomStringConvertible? = nil,
        subtitle2: CustomStringConvertible? = nil,
        description: CustomStringConvertible? = nil,
        titleLineLimit: Int? = nil
    ) {
        self.eyebrow = eyebrow
        self.eyebrowBadge = eyebrowBadge
        self.title = title
        self.badge = badge
        self.subtitleBadge = subtitleBadge
        self.subtitle = subtitle
        self.subtitle2 = subtitle2
        self.description = description
        self.titleLineLimit = titleLineLimit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: .margin8) {
                if let eyebrow {
                    ThemeText(eyebrow, style: .subhead)
                        .multilineTextAlignment(.leading)
                }

                if let eyebrowBadge {
                    BadgeViewNew(eyebrowBadge)
                }
            }

            HStack(spacing: .margin8) {
                if let title {
                    if let titleLineLimit {
                        ThemeText(title, style: .headline2)
                            .multilineTextAlignment(.leading)
                            .lineLimit(titleLineLimit)
                    } else {
                        ThemeText(title, style: .headline2)
                            .multilineTextAlignment(.leading)
                    }
                }

                if let badge {
                    BadgeViewNew(badge)
                }
            }

            HStack(spacing: .margin8) {
                if let subtitleBadge {
                    BadgeViewNew(subtitleBadge)
                }

                HStack(spacing: .margin4) {
                    if let subtitle {
                        ThemeText(subtitle, style: .subhead)
                            .multilineTextAlignment(.leading)
                    }

                    if let subtitle2 {
                        ThemeText(subtitle2, style: .subhead)
                            .multilineTextAlignment(.leading)
                    }
                }
            }

            if let description {
                ThemeText(description, style: .captionSB)
                    .multilineTextAlignment(.leading)
            }
        }
    }
}
