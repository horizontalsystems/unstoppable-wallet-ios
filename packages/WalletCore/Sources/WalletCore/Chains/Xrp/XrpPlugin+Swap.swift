import MarketKit

extension XrpPlugin: SwapCapability {
    func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapXrpFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .xrp else {
            return nil
        }

        return try XrpKitManager.address(accountType: account.type)
    }
}
