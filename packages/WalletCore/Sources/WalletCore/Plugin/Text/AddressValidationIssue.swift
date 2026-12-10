import Foundation

/// Why a plugin rejects a recipient address: the host supplies the caution's words. Shown as an error.
public enum AddressValidationIssue: Equatable, Sendable {
    /// "Invalid Address"
    case invalidAddress
    /// The address is the account's own: `coinCode` names the coin in the text.
    case ownAddress(coinCode: String)
    /// A reason the plugin localized itself.
    case custom(title: String?, text: String)
}
