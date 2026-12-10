import MarketKit

/// Supplies the restore-settings handlers and the restore-setting values of the plugin's blockchains.
///
/// Handler lists are constants: they must not depend on `bootstrap`, since they may be read from an un-bootstrapped
/// instance (tests); `Core.init` reads them once, on the main thread, after `bootstrap`.
public protocol RestoreSettingsCapability: BlockchainPlugin {
    /// Appended to `RestoreSettingsHandlerFactory` after the built-in handlers and before the host's (`RestoreSettingsUI`),
    /// in plugin order, and asked only about the plugin's own blockchains (its `descriptors`).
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

    /// The heights and dates of a blockchain whose wallets scan from a birthday height; nil when it has none.
    /// Pure; called on the main thread.
    func birthdayInputProvider(blockchainType: BlockchainType) -> IBirthdayInputProvider?
    /// The value a wallet created now gets for the setting; nil when the plugin has none for it.
    /// Pure; called on any thread.
    func createdAccountValue(type: RestoreSettingType, blockchainType: BlockchainType) -> String?
}

public extension RestoreSettingsCapability {
    func birthdayInputProvider(blockchainType _: BlockchainType) -> IBirthdayInputProvider? {
        nil
    }

    func createdAccountValue(type _: RestoreSettingType, blockchainType _: BlockchainType) -> String? {
        nil
    }
}
