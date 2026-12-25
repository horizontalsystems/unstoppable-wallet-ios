import Foundation
import MarketKit

/// A blockchain whose addresses the watch screen recognises.
public struct WatchAddressSupport {
    public let blockchainType: BlockchainType
    /// Position among the watch screen's address parsers; lower is tried first.
    public let priority: Int
    /// Whether the screen also resolves a domain name to an address of this blockchain.
    public let withEns: Bool

    public init(blockchainType: BlockchainType, priority: Int, withEns: Bool = true) {
        self.blockchainType = blockchainType
        self.priority = priority
        self.withEns = withEns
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

/// Supplies the account rules of the plugin's blockchains: token support, watch accounts and private-key restore.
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
