import MarketKit
import WalletCore

extension NearPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapNearFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .near else {
            return nil
        }

        return try kitManager.address(account: account)
    }
}
