import Foundation

/// Supplies the restore settings handlers (such as an account picker) of a plugin's blockchains.
public protocol RestoreSettingsUI: ChainUI {
    /// Appended to `RestoreSettingsHandlerFactory` after the built-in and the plugins' handlers, and asked only about
    /// the blockchains of the plugin `pluginId` names. A constant: read once from `Core.init`.
    ///
    /// `accountType` is the account being restored or opened and may carry secret material (mnemonic, passphrase,
    /// private key). Derive from it only the public data the handler needs, inside `instance`; do not keep the
    /// `AccountType`, a seed or a private key in the returned handler, and do not log, persist or send it (see
    /// `docs/CRYPTO_GUIDELINES.md` §1).
    ///
    /// Each handler's `instance(blockchainType:accountType:)` is also called at launch in debug builds, with a nil
    /// account type, to check that no two handlers claim one blockchain: it must be pure and cheap and must not touch
    /// key material.
    var restoreSettingsHandlers: [RestoreSettingsHandler.Type] { get }
}
