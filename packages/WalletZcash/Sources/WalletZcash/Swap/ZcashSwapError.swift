import WalletCore

/// The errors of a Zcash swap leg. Thrown bare and rendered by case name (`Error.smartDescription`), with the names
/// the core error enums gave them.
enum ZcashSwapError: Error {
    case noZcashAdapter
    case noProposal
    case noActiveAccount
    case noDestinationAddress
}
