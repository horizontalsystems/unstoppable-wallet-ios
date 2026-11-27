import MarketKit

/// A blockchain whose addresses the watch screen recognises.
public struct WatchAddressSupport {
    public let blockchainType: BlockchainType
    /// Position among the watch screen's address parsers; lower is tried first.
    public let priority: Int

    public init(blockchainType: BlockchainType, priority: Int) {
        self.blockchainType = blockchainType
        self.priority = priority
    }
}

/// Supplies the account rules of the plugin's blockchains: token support and watch accounts.
public protocol AccountCapability: BlockchainPlugin {
    /// nil when the token is not on one of the plugin's blockchains. Pure; called on any thread.
    func supports(accountType: AccountType, token: Token) -> Bool?
    /// A constant.
    var watchAddressSupports: [WatchAddressSupport] { get }
    /// The watch account a parsed address opens; nil when the address is not the plugin's.
    func watchAccountType(address: Address) throws -> AccountType?
}
