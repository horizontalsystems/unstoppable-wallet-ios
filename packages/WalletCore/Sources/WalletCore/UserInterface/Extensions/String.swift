import Foundation

public extension String {
    func stripping(prefix: String?) -> String {
        if let prefix, hasPrefix(prefix) {
            return String(dropFirst(prefix.count))
        }

        return self
    }

    /// The string cut to the first and last `shortenedKeptCount` characters of its body, joined by
    /// `shortenedSeparator`. A known address scheme (`shortenedSchemes`, up to the first `:`) is kept whole and not
    /// counted; any other text before a `:` is part of the body. A body that shortening would not make shorter is
    /// returned as it is.
    var shortened: String {
        let scheme = uriSchemePrefix
        let body = dropFirst(scheme.count)

        guard body.count > String.shortenedKeptCount * 2 + String.shortenedSeparator.count else {
            return self
        }

        return String(scheme) + String(body.prefix(String.shortenedKeptCount)) + String.shortenedSeparator + String(body.suffix(String.shortenedKeptCount))
    }

    var pastedSingleLine: String {
        replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    internal static let placeholder = "----"
}

extension String {
    /// The character between the two kept ends of a shortened string (U+2026)
    static let shortenedSeparator = "\u{2026}"
    /// The characters a shortened string keeps at each end of its body
    private static let shortenedKeptCount = 6
    /// The schemes that are part of an address's canonical form in this app: Bitcoin Cash and eCash CashAddr on mainnet
    /// (their descriptors keep the scheme, `removesUriScheme: false`)
    private static let shortenedSchemes: Set<String> = ["bitcoincash", "ecash"]

    /// The leading known address scheme with its `:`, or empty when the text before the first `:` is not one
    private var uriSchemePrefix: Substring {
        guard let colon = firstIndex(of: ":"), String.shortenedSchemes.contains(self[..<colon].lowercased()) else {
            return ""
        }

        return self[...colon]
    }
}
