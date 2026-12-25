import MarketKit

/// A step the account must take before a swap can deliver a token, such as opening a trust line for it: the title of
/// the button that starts it, and the step the swap screen hands back to the host's `PreSwapUI.preSwapView`.
public struct SwapActivation {
    public let title: String
    public let step: MultiSwapPreSwapStep

    public init(title: String, step: MultiSwapPreSwapStep) {
        self.title = title
        self.step = step
    }
}

/// What a plugin says of an enabled wallet's own address as a swap destination.
public enum SwapExistingDestination {
    /// The wallet's address to deliver to.
    case address(String)
    /// The plugin owns the wallet but has no address of it to name: the account's derived address applies,
    /// not the wallet's receive address.
    case unavailable
    /// The wallet's address is not known yet (the wallet has not opened), and no other address may stand in for it:
    /// the swap cannot name a destination until it is.
    case notReady
    /// The wallet could not be opened and is not being opened again until the user refreshes; no other address may
    /// stand in for it.
    case walletUnavailable
}

/// The kind of account address `SwapCapability.swapDestinationAddress(token:account:kind:)` derives, for a chain
/// with transparent and shielded addresses such as Zcash. Every other chain has only `.transparent`, its one address.
public enum SwapAccountAddressKind: Equatable {
    /// The account's default address: the transparent one where the chain has several
    case transparent
    /// The address the wallet's receive screen shows: unified, or Sapling for a Zcash viewing key with a Sapling
    /// part. For sending only: a swap route refuses a Sapling recipient
    case shielded
    /// Always a unified address, never a Sapling one: for swap recipients
    case unified
}

/// An account address a plugin built from named receivers, such as a Zcash unified address.
public struct SwapBuiltAddress {
    public let address: String
    /// true when the running wallet built it; false when it was derived from the account alone.
    public let existing: Bool

    public init(address: String, existing: Bool) {
        self.address = address
        self.existing = existing
    }
}

/// What the plugin reads from a typed recipient address, for checks against a swap route's address rules.
public struct SwapRecipientDescription: Equatable {
    public enum Kind: Equatable {
        case transparent
        case tex
        case sapling
        case unified
    }

    public let kind: Kind
    /// The receivers a unified address carries, as the swap server names them (`orchard`, `sapling`,
    /// `transparent`); nil when they cannot be read.
    public let receivers: Set<String>?

    public init(kind: Kind, receivers: Set<String>? = nil) {
        self.kind = kind
        self.receivers = receivers
    }
}

/// Supplies the swap pieces of the plugin's blockchains.
public protocol SwapCapability: BlockchainPlugin {
    /// A constant: must not depend on `bootstrap`, since it may be read from an un-bootstrapped instance (tests);
    /// `Core.init` reads it once, on the main thread, after `bootstrap`.
    var swapBroadcasters: [ISwapBroadcasterType.Type] { get }

    /// Called from `Core.init`, after `bootstrap` and before `Core.instance` is set: must not read `Core.shared`. An app with a
    /// swap provider of its own may call it again, after launch.
    func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder]

    /// The account's own address on `blockchainType`, used as a swap destination when no wallet is enabled.
    /// Called off the main thread; nil when the plugin has no rule for this type.
    func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String?

    /// The account's own address for `token`, used as a swap destination when no wallet is enabled. Called off the
    /// main thread; nil when the plugin has no rule for the token. Defaults to `swapDestinationAddress(blockchainType:account:)`.
    func swapDestinationAddress(token: Token, account: Account) async throws -> String?

    /// The account's own address of `kind` for `token`, derived from the account alone: no running adapter is
    /// consulted and the account need not be the active one (the address page offers other wallets' addresses
    /// through it). Called off the main thread; nil when the plugin has no rule for the token or the kind.
    /// Defaults to `swapDestinationAddress(token:account:)` for `.transparent` and nil for the other kinds. A plugin
    /// whose `swapDestinationAddress(token:account:)` forwards to this method must implement this method too, since
    /// the default forwards `.transparent` back to the two-argument one.
    func swapDestinationAddress(token: Token, account: Account, kind: SwapAccountAddressKind) async throws -> String?

    /// The enabled wallet's own address as a swap destination, asked before the generic receive address of the
    /// adapter. nil when the plugin has no rule of its own for this adapter, so the generic resolution applies.
    func swapExistingDestinationAddress(token: Token, adapter: IAdapter) -> SwapExistingDestination?

    /// The same answer for a wallet of `token` that is enabled but has no adapter yet (still being created). nil when
    /// the plugin has no rule of its own, so the account's derived address applies.
    func swapDestinationWithoutAdapter(token: Token) -> SwapExistingDestination?

    /// The account's address for `token` built from `receivers` (as the swap server names them). With
    /// `allowGenerated` false only the running wallet's address is returned; with it true an address derived from
    /// the account alone is returned when the wallet does not run. nil when the plugin builds no such address.
    func swapAddress(token: Token, account: Account, receivers: [String], allowGenerated: Bool) async throws -> SwapBuiltAddress?

    /// Every address that may fund a deposit from the wallet of `token`, for the sender check of a swap: on a UTXO chain
    /// the address of each spendable output. Empty when the senders cannot be determined, which the check treats as
    /// inconclusive. One output whose address is unknown means returning an empty list, never the known addresses alone;
    /// the host also treats a list containing a blank entry as empty. nil when the plugin has no rule of its own for this
    /// adapter, so the built-in rule applies: the receive address, except on a UTXO chain (the Bitcoin family), where the
    /// check is inconclusive and a route that requires it is refused. A UTXO plugin must therefore implement this method.
    /// Called off the main thread.
    func swapSourceAddresses(token: Token, adapter: IAdapter) -> [String]?

    /// What `address` is on `blockchainType`, for the swap route checks; nil when it is not an address there.
    /// Pure; called on any thread.
    func swapRecipientDescription(blockchainType: BlockchainType, address: String) -> SwapRecipientDescription?

    /// The step the active account must take before a swap can deliver `tokenOut`; nil when none, or when the
    /// account's state is not known yet (the provider's own check at commit stays the authority).
    /// Called off the main thread, for every quote of a round.
    func swapActivation(tokenOut: Token) -> SwapActivation?

    /// The tokens a uswap-server asset of `blockchainType` names, given the server's `identifier`, `address` and
    /// `ticker` for it; empty when the asset names none. nil when the plugin has no rule of its own for `blockchainType`,
    /// so the generic mapping applies. Pure; called on any thread.
    func uSwapTokenQueries(blockchainType: BlockchainType, identifier: String, address: String?, ticker: String?) -> [TokenQuery]?
}

public extension SwapCapability {
    func swapDestinationAddress(token: Token, account: Account) async throws -> String? {
        try swapDestinationAddress(blockchainType: token.blockchainType, account: account)
    }

    func swapDestinationAddress(token: Token, account: Account, kind: SwapAccountAddressKind) async throws -> String? {
        guard kind == .transparent else {
            return nil
        }

        return try await swapDestinationAddress(token: token, account: account)
    }

    func swapExistingDestinationAddress(token _: Token, adapter _: IAdapter) -> SwapExistingDestination? {
        nil
    }

    func swapDestinationWithoutAdapter(token _: Token) -> SwapExistingDestination? {
        nil
    }

    func swapAddress(token _: Token, account _: Account, receivers _: [String], allowGenerated _: Bool) async throws -> SwapBuiltAddress? {
        nil
    }

    func swapSourceAddresses(token _: Token, adapter _: IAdapter) -> [String]? {
        nil
    }

    func swapRecipientDescription(blockchainType _: BlockchainType, address _: String) -> SwapRecipientDescription? {
        nil
    }

    func uSwapTokenQueries(blockchainType _: BlockchainType, identifier _: String, address _: String?, ticker _: String?) -> [TokenQuery]? {
        nil
    }

    func swapActivation(tokenOut _: Token) -> SwapActivation? {
        nil
    }
}
