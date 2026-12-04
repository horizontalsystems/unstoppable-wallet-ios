import Foundation

public extension String {
    func stripping(prefix: String?) -> String {
        if let prefix, hasPrefix(prefix) {
            return String(dropFirst(prefix.count))
        }

        return self
    }

    var shortened: String {
        guard count > 9 else {
            return self
        }

        let excludedPrefixes = ["0x", "bc", "bnb", "ltc", "bitcoincash:", "ecash:", "xpub", "ypub", "zpub", "Ltub", "Mtub"]

        var extraPrefix = 0

        for excludedPrefix in excludedPrefixes {
            if hasPrefix(excludedPrefix) {
                extraPrefix = excludedPrefix.count
                break
            }
        }

        return String(prefix(extraPrefix + 4)) + "..." + String(suffix(4))
    }

    var pastedSingleLine: String {
        replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    internal static let placeholder = "----"
}
