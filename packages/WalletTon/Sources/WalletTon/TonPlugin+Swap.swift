import MarketKit
import WalletCore

extension TonPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapTonFinalQuoteBuilder(accountManager: accountManager, adapterManager: adapterManager, kitManager: kitManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: WalletCore.Account) throws -> String? {
        guard blockchainType == .ton else {
            return nil
        }

        return try TonKitManager.address(accountType: account.type)
    }
}
