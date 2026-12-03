import MarketKit

extension TonPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapTonFinalQuoteBuilder(accountManager: accountManager, adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .ton else {
            return nil
        }

        return try TonKitManager.address(accountType: account.type)
    }
}
