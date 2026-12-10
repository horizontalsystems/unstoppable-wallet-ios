import MarketKit
import SwiftUI

/// Supplies the screens of the pre-swap steps a plugin's `SwapCapability.swapActivation(tokenOut:)` returns.
public protocol PreSwapUI: ChainUI {
    /// The screen of `step`; nil when `step` is not one of the plugin's. It calls `onSuccess` once the step is done,
    /// and dismisses itself through `isPresented`. Called from the swap screen's view builder.
    func preSwapView(step: MultiSwapPreSwapStep, tokenOut: Token, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView?
}
