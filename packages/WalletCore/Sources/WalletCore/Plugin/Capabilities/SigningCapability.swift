/// The keys the plugin's chains use.
public protocol SigningCapability: BlockchainPlugin {
    /// The public keys to store for the account (`AccountPublicKeyManager`), whether or not its coins are enabled; empty for
    /// an account the chains do not support. Pure; called on any thread, and for accounts that are not saved yet.
    func publicKeyRequests(account: Account) -> [PublicKeyRequest]
}
