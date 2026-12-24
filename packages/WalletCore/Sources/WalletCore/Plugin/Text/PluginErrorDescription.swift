import Foundation

/// What a plugin's error says: a generic text the host supplies, or the plugin's own text.
public enum PluginErrorDescription: Equatable, Sendable {
    /// "Invalid Address"
    case invalidAddress
    /// "Insufficient balance"
    case insufficientBalance
    /// "A send is in progress. Try again in a moment."
    case sendInProgress
    /// "Sending to yourself is not supported"
    case sendToSelf
    /// "Invalid contract address"
    case invalidContractAddress
    /// "Contract address not found in <blockchain> blockchain"
    case contractAddressNotFound(blockchain: String)
    /// "Token Syncing"
    case tokenSyncing
    /// "Token Not Synced"
    case tokenNotSynced
    /// Text the plugin localized itself.
    case custom(String)
}

/// An error of a plugin whose description the host words: `localizedDescription` and `smartDescription` read the
/// mapped text, so the screens that show an error need no change.
public protocol PluginDescribedError: LocalizedError {
    var pluginErrorDescription: PluginErrorDescription { get }
}

public extension PluginDescribedError {
    var errorDescription: String? {
        pluginErrorDescription.localized
    }
}
