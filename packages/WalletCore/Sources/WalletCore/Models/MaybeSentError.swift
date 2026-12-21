import Foundation

/// A send error after which the transaction may still have reached the network: a flow must not offer a fresh quote
/// for a retry or record the send as failed, but keep tracking it as pending.
public protocol MaybeSentError: Error {}

public extension Error {
    /// The error, or the error it converts to, is a `MaybeSentError`.
    var isMaybeSent: Bool {
        self is MaybeSentError || convertedError is MaybeSentError
    }
}
