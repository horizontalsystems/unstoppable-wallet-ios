import MarketKit
import SwiftUI
import WalletCore

extension StellarPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapStellarFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .stellar else {
            return nil
        }

        return try StellarKitManager.accountId(accountType: account.type)
    }

    public func swapActivation(tokenOut: Token) -> SwapActivation? {
        StellarActivationHelper(kitManager: kitManager).activation(tokenOut: tokenOut)
    }

    public func preSwapView(step: MultiSwapPreSwapStep, tokenOut: Token, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) -> AnyView? {
        StellarActivationHelper(kitManager: kitManager).preSwapView(step: step, tokenOut: tokenOut, isPresented: isPresented, onSuccess: onSuccess)
    }
}
