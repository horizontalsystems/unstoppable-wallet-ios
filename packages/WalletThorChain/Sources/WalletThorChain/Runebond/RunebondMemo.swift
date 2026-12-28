import BigInt
import Foundation

/// The memo RUNEBond reads as a whitelist request: `TB:WHT:<node>:<provider>:<amount>[:<affiliate>]`.
enum RunebondMemo {
    private static let prefix = ["TB", "WHT"]

    /// `amount` is the bond the provider intends to make, in base units; nil when it is zero.
    static func whitelistRequest(nodeAddress: String, providerAddress: String, amount: BigUInt) -> String? {
        guard amount > 0 else {
            return nil
        }

        return (prefix + [nodeAddress, providerAddress, amount.description]).joined(separator: ":")
    }

    /// The node and the intended bond of a request made for `walletAddress`. A memo that names another provider asks for
    /// that address, not for this account, and is not parsed.
    static func parse(_ memo: String?, walletAddress: String) -> (nodeAddress: String, amount: BigUInt)? {
        guard let parts = memo?.split(separator: ":", omittingEmptySubsequences: false).map(String.init),
              parts.count >= 5, Array(parts.prefix(2)) == prefix,
              let nodeAddress = RunebondMapper.address(parts[2]),
              parts[3].isEmpty || parts[3].caseInsensitiveCompare(walletAddress) == .orderedSame,
              let amount = RunebondMapper.units(parts[4]), amount > 0
        else {
            return nil
        }

        return (nodeAddress, amount)
    }
}
