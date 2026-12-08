import MarketKit
import SwiftUI

/// A step the account must take before a swap can deliver a token, such as opening a trust line for it: the title of
/// the button that starts it, and the step the swap screen hands back to `SwapCapability.preSwapView`.
public struct SwapActivation {
    public let title: String
    public let step: MultiSwapPreSwapStep

    public init(title: String, step: MultiSwapPreSwapStep) {
        self.title = title
        self.step = step
    }
}

/// Supplies the swap pieces of the plugin's blockchains.
public protocol SwapCapability: BlockchainPlugin {
    /// A constant: read before `bootstrap`, from an un-bootstrapped instance.
    var swapBroadcasters: [ISwapBroadcasterType.Type] { get }

    /// Called from `Core.init`, after `bootstrap` and before `Core.instance` is set: must not read `Core.shared`. An app with a
    /// swap provider of its own may call it again, after launch.
    func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder]

    /// The account's own address on `blockchainType`, used as a swap destination when no wallet is enabled.
    /// Called off the main thread; nil when the plugin has no rule for this type.
    func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String?

    /// The step the active account must take before a swap can deliver `tokenOut`; nil when none, or when the
    /// account's state is not known yet (the provider's own check at commit stays the authority).
    /// Called off the main thread, for every quote of a round.
    func swapActivation(tokenOut: Token) -> SwapActivation?
    /// The screen of a step `swapActivation(tokenOut:)` returned; nil when `step` is not one of the plugin's.
    /// It calls `onSuccess` once the step is done, and dismisses itself through `isPresented`.
    /// Called on the main thread, from the swap screen's view builder (not actor-isolated, as it is).
    func preSwapView(step: MultiSwapPreSwapStep, tokenOut: Token, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView?

    /// The tokens a uswap-server asset of `blockchainType` names, given the server's `identifier`, `address` and
    /// `ticker` for it; empty when the asset names none. nil when the plugin has no rule of its own for `blockchainType`,
    /// so the generic mapping applies. Pure; called on any thread.
    func uSwapTokenQueries(blockchainType: BlockchainType, identifier: String, address: String?, ticker: String?) -> [TokenQuery]?
}

public extension SwapCapability {
    func uSwapTokenQueries(blockchainType _: BlockchainType, identifier _: String, address _: String?, ticker _: String?) -> [TokenQuery]? {
        nil
    }

    func swapActivation(tokenOut _: Token) -> SwapActivation? {
        nil
    }

    func preSwapView(step _: MultiSwapPreSwapStep, tokenOut _: Token, isPresented _: Binding<Bool>, onSuccess _: @escaping () -> Void) -> AnyView? {
        nil
    }
}
