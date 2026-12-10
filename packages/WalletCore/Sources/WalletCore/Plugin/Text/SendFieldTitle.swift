import Foundation

/// The title of a send confirmation field a plugin builds: a generic word the host supplies, or the plugin's own text.
public enum SendFieldTitle: Equatable, Sendable {
    /// "Network Fee"
    case networkFee
    /// "Fee"
    case fee
    /// "Memo"
    case memo
    /// "To"
    case to
    /// "Method"
    case method
    /// Text the plugin localized itself.
    case custom(String)
}
