import WalletCore

/// The shielding a spend step asks for.
public struct ZcashShieldStep {
    /// Shields the transparent balance the handler sees now, to the wallet's own unified address. Read only when the
    /// step's screen is built: it reads the address on the calling thread.
    public var sendData: SendData {
        makeSendData()
    }

    let makeSendData: () -> SendData
    /// Refreshes the handler's state, then calls its argument, on any thread.
    let refresh: (@escaping () -> Void) -> Void

    /// Call after the shielding was sent and before the form re-reads the step: refreshes the handler's state.
    /// Returns at once when the handler is gone.
    public func completed() async {
        await withCheckedContinuation { continuation in
            refresh {
                continuation.resume()
            }
        }
    }
}

public extension ZcashPlugin {
    /// nil unless `handler` is the Zcash shield step handler. Creating the step reads nothing and has no side effect, so
    /// it also answers whether the step has a screen.
    func shieldStep(handler: ISpendStepHandler) -> ZcashShieldStep? {
        (handler as? ZcashShieldStepHandler)?.shieldStep
    }
}
