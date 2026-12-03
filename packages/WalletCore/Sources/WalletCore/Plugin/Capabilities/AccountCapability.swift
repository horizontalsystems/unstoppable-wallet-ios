import MarketKit
import SwiftUI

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

/// A row of the Private Keys or Public Keys screen that opens a key screen of the plugin's blockchains.
public struct KeyScreenItem {
    public let title: String
    /// The footer under the row.
    public let description: String
    /// The page the keys screen logs as opened when the row's screen first appears; nil logs nothing.
    public let statPage: StatPage?
    public let testTag: String
    public let destination: () -> AnyView

    public init(title: String, description: String, statPage: StatPage?, testTag: String, destination: @escaping () -> AnyView) {
        self.title = title
        self.description = description
        self.statPage = statPage
        self.testTag = testTag
        self.destination = destination
    }
}

/// Supplies the account rules of the plugin's blockchains: token support, watch accounts, private-key restore and
/// the rows of the key screens.
public protocol AccountCapability: BlockchainPlugin {
    /// nil when the token is not on one of the plugin's blockchains. Pure; called on any thread.
    func supports(accountType: AccountType, token: Token) -> Bool?
    /// A constant.
    var watchAddressSupports: [WatchAddressSupport] { get }
    /// The watch account a parsed address opens; nil when the address is not the plugin's.
    func watchAccountType(address: Address) throws -> AccountType?

    /// The account a private key restores; nil when `privateKey` is not a key of the plugin's blockchains.
    /// Pure; called on the main thread. The restore screen offers it after the built-in key types.
    func accountType(privateKey: String) -> AccountType?
    /// The rows the Private Keys screen shows for the account, after the built-in EVM and Tron rows. The only plugin
    /// hook for secret material: the screen opens behind the private-key unlock gate.
    /// Called on the main thread, from the screen's view builder (not actor-isolated, as it is).
    func privateKeyItems(account: Account) -> [KeyScreenItem]
    /// The rows the Public Keys screen shows for the account, after the built-in account extended public key row.
    /// The screen opens outside the private-key unlock gate, so these rows and their screens never show secret
    /// material; secrets belong in `privateKeyItems(account:)`.
    /// Called on the main thread, from the screen's view builder (not actor-isolated, as it is).
    func publicKeyItems(account: Account) -> [KeyScreenItem]
}

public extension AccountCapability {
    func accountType(privateKey _: String) -> AccountType? {
        nil
    }

    func privateKeyItems(account _: Account) -> [KeyScreenItem] {
        []
    }

    func publicKeyItems(account _: Account) -> [KeyScreenItem] {
        []
    }
}
