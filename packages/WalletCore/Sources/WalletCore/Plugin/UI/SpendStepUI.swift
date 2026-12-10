import SwiftUI

/// Supplies the screens of the spend steps a plugin's `SpendStepHandler`s return, such as shielding transparent ZEC.
public protocol SpendStepUI: ChainUI {
    /// The screen the step's button opens; nil when `handler` is not one of the plugin's. It calls `onSuccess` once the
    /// step is done, and dismisses itself through `isPresented`. Asked before `ISpendStepHandler.view(isPresented:onSuccess:)`.
    ///
    /// Called on the main thread, possibly only to test whether a screen exists (see `hasSpendStepView(handler:)`):
    /// build the view only, create its state lazily (`@StateObject`), and cause no side effect.
    func spendStepView(handler: ISpendStepHandler, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView?
    /// Whether `spendStepView(handler:isPresented:onSuccess:)` returns a screen for `handler`. Called on the main
    /// thread. The default builds the view and checks it; override it when building is not cheap.
    func hasSpendStepView(handler: ISpendStepHandler) -> Bool
}

public extension SpendStepUI {
    func hasSpendStepView(handler: ISpendStepHandler) -> Bool {
        spendStepView(handler: handler, isPresented: .constant(false), onSuccess: {}) != nil
    }
}
