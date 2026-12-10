import SwiftUI

/// A row of the Private Keys or Public Keys screen that opens a key screen of the plugin's blockchains.
public struct KeyScreenItem {
    /// Where the row sits on its screen.
    public enum Placement {
        /// After the built-in rows that precede the plugin rows: the EVM and Tron rows on Private Keys, the account
        /// extended public key row on Public Keys.
        case standard
        /// After every `.standard` plugin row: at the end of Private Keys (after the account extended private key
        /// row), and before the `.last` rows on Public Keys.
        case end
        /// After every `.end` plugin row, at the end of its screen.
        case last
    }

    public let title: String
    /// The footer under the row.
    public let description: String
    /// The page the keys screen logs as opened when the row's screen first appears; nil logs nothing.
    public let statPage: StatPage?
    public let testTag: String
    public let placement: Placement
    public let destination: () -> AnyView

    public init(title: String, description: String, statPage: StatPage?, testTag: String, placement: Placement = .standard, destination: @escaping () -> AnyView) {
        self.title = title
        self.description = description
        self.statPage = statPage
        self.testTag = testTag
        self.placement = placement
        self.destination = destination
    }
}
