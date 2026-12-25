import Foundation

/// The icon of a send confirmation field a plugin builds: the host supplies the image.
public enum SendFieldIcon: Equatable, Sendable {
    /// The arrow of an outgoing amount.
    case outgoing
    /// The lock of a time-locked amount.
    case lock
}
