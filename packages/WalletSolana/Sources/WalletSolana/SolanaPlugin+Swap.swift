import MarketKit
import WalletCore

extension SolanaPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapSolanaFinalQuoteBuilder(adapterManager: adapterManager, solanaKitManager: kitManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .solana else {
            return nil
        }

        return try SolanaKitManager.address(accountType: account.type)
    }
}
