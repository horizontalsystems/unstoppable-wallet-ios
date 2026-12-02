import MarketKit
import WalletCore

extension XrpPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapXrpFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .xrp else {
            return nil
        }

        return try XrpKitManager.address(accountType: account.type)
    }
}
