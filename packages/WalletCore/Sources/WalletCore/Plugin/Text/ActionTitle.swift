import Foundation

/// The title of a button or option a plugin offers: a generic word the host supplies, or the plugin's own text.
public enum ActionTitle: Equatable, Sendable {
    /// "Send"
    case send
    /// "Resend"
    case resend
    /// Text the plugin localized itself.
    case custom(String)
}
