import Combine
import Foundation
import MarketKit
import SwiftUI

/// Funds a chain makes spendable through a step the user starts from a send or swap form, such as shielding
/// transparent ZEC, or by waiting for confirmations. The adapter's available balance already counts them; the
/// forms ask the step before their own amount checks and know only its button and screen. An instance is made
/// per form and wallet.
public protocol ISpendStepHandler {
    /// The blockchain whose plugin owns the handler: only that plugin's `SpendStepUI` is asked for its screen. nil asks
    /// every provider.
    var blockchainType: BlockchainType? { get }
    /// The step `amount` needs, or nil when the spendable balance covers it or the whole balance does not.
    func step(amount: Decimal) -> SpendStep?
    /// `view(isPresented:onSuccess:)` is the handler's own screen. false for a handler whose screen a host's
    /// `SpendStepUI` supplies: without one the step's button presents nothing.
    var hasBuiltInView: Bool { get }
    /// The screen the step's button opens, presented through the Coordinator.
    func view(isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView
    var updatedPublisher: AnyPublisher<Void, Never> { get }
}

public extension ISpendStepHandler {
    var blockchainType: BlockchainType? {
        nil
    }

    var hasBuiltInView: Bool {
        true
    }

    /// No screen of the handler's own: a host's `SpendStepUI` supplies it, and the handler sets `hasBuiltInView` false.
    func view(isPresented _: Binding<Bool>, onSuccess _: @escaping () -> Void) -> AnyView {
        AnyView(EmptyView())
    }
}

/// The screen a spend step's button opens: the host's `SpendStepUI` first, then the handler's own when it has one.
/// Called on the main thread.
enum SpendStepScreen {
    /// There is a screen to present. When there is none the button does nothing, as when its sheet is dismissed: the
    /// step stays required.
    static func isAvailable(handler: ISpendStepHandler) -> Bool {
        handler.hasBuiltInView || Core.shared.registry.hasSpendStepView(handler: handler)
    }

    static func view(handler: ISpendStepHandler, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView {
        if let view = Core.shared.registry.spendStepView(handler: handler, isPresented: isPresented, onSuccess: onSuccess) {
            return view
        }

        return handler.hasBuiltInView ? handler.view(isPresented: isPresented, onSuccess: onSuccess) : AnyView(EmptyView())
    }
}

public enum SpendStep: Equatable {
    case required(title: String)
    /// The form waits: a running step with its `progress` in 0...1, or confirmations with no progress to show.
    case pending(title: String, progress: Double?)
}

/// What the funds a form checks are about to be spent on; the step's button names it.
public enum SpendStepPurpose {
    case send
    case swap
}

/// The base of a chain's spend-step handler: `SpendStepHandlerFactory` asks each registered subclass in turn.
open class SpendStepHandler {
    public init() {}

    /// nil when the chain has no such step for the wallet
    open class func instance(wallet _: Wallet, purpose _: SpendStepPurpose) -> ISpendStepHandler? {
        nil
    }
}
