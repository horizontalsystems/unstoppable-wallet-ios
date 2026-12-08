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
    /// Where the row sits on its screen.
    public enum Placement {
        /// After the built-in rows that precede the plugin rows: the EVM and Tron rows on Private Keys, the account
        /// extended public key row on Public Keys.
        case standard
        /// After every `.standard` plugin row: at the end of Private Keys (after the account extended private key
        /// row), and before the Zcash viewing key row on Public Keys.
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

/// A mnemonic word list of a plugin's own, which the restore screen accepts besides BIP39 (such as a chain's legacy
/// seed phrase). Pure; called on the main thread.
public protocol MnemonicWordList {
    /// The number of words of a phrase of this list: a phrase whose words are all in both lists is this list's when it
    /// has this many words.
    var wordCount: Int { get }
    func isValid(word: String, partial: Bool) -> Bool
    /// The words that start with `prefix`.
    func suggestions(prefix: String) -> [String]
    /// Throws when the phrase's checksum does not hold.
    func validateChecksum(words: [String]) throws
    /// The account the phrase restores; `passphrase` is empty when the user entered none.
    func accountType(words: [String], passphrase: String) -> AccountType
}

/// The state of a watch input that needs a view key besides the address: the account it opens, once the view key is
/// valid, and the error the view key field shows.
public struct WatchViewKeyResult {
    public let accountType: AccountType?
    public let viewKeyError: String?

    public init(accountType: AccountType?, viewKeyError: String?) {
        self.accountType = accountType
        self.viewKeyError = viewKeyError
    }
}

/// A watch link of a plugin's (such as `monero_wallet:`), read into the address, its view key and the birthday height.
public struct WatchLink {
    public let address: Address
    public let viewKey: String
    public let birthdayHeight: Int?

    public init(address: Address, viewKey: String, birthdayHeight: Int?) {
        self.address = address
        self.viewKey = viewKey
        self.birthdayHeight = birthdayHeight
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

    /// The plugin's own mnemonic word list, which the restore screen accepts besides BIP39; nil for none. The screen
    /// takes the first plugin's. A constant.
    var mnemonicWordList: MnemonicWordList? { get }
    /// Whether a watch address of `blockchainType` needs a view key besides it: the watch screen then shows the view
    /// key field and asks `watchAccountType(address:viewKey:viewKeyRequired:)`. Pure; called on the main thread.
    func watchRequiresViewKey(blockchainType: BlockchainType) -> Bool
    /// The state of a watch address of the plugin's and its view key; nil when the address is not the plugin's.
    /// `viewKeyRequired` is true once the user tried to proceed, so an empty view key shows an error.
    /// Pure; called on the main thread.
    func watchAccountType(address: Address, viewKey: String, viewKeyRequired: Bool) -> WatchViewKeyResult?
    /// A watch link of the plugin's, which the watch screen reads before the address parsers; nil when `uri` is not one.
    /// Pure; called on the main thread.
    func watchLink(uri: AddressUri) -> WatchLink?
    /// The watch account a viewing key opens, such as a Zcash Unified Full Viewing Key; nil when `viewingKey` is not a
    /// key of the plugin's. The watch screen asks after the address parsers, and a backup's viewing-key account is
    /// read through it. Pure; called on any thread.
    func watchAccountType(viewingKey: String) -> AccountType?
    /// What the account shows where a watch account shows its address, when the plugin derives it (such as from a
    /// viewing key); nil when the account is not the plugin's or the address does not derive. Called on any thread.
    func watchAddress(accountType: AccountType) -> String?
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

    var mnemonicWordList: MnemonicWordList? {
        nil
    }

    func watchRequiresViewKey(blockchainType _: BlockchainType) -> Bool {
        false
    }

    func watchAccountType(address _: Address, viewKey _: String, viewKeyRequired _: Bool) -> WatchViewKeyResult? {
        nil
    }

    func watchLink(uri _: AddressUri) -> WatchLink? {
        nil
    }

    func watchAccountType(viewingKey _: String) -> AccountType? {
        nil
    }

    func watchAddress(accountType _: AccountType) -> String? {
        nil
    }
}
