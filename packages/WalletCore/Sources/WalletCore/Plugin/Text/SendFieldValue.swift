import Foundation

/// A value text a plugin shows in a send confirmation field or a transaction summary: a generic word the host supplies,
/// or the plugin's own text.
public enum SendFieldValue: Equatable, Sendable {
    /// "Swap"
    case swap
    /// "Completed"
    case completed
    /// "Transaction can not be parsed"
    case unparsedTransaction
    /// Text the plugin localized itself.
    case custom(String)
}
