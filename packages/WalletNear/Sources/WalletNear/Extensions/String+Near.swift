import Foundation

extension String {
    /// A long account id cut to its first and last four characters, as the NEAR account picker shows an implicit account.
    var nearShortened: String {
        guard count > 9 else {
            return self
        }

        return String(prefix(4)) + "..." + String(suffix(4))
    }
}
