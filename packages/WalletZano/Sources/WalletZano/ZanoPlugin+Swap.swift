import MarketKit
import WalletCore

extension ZanoPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapZanoFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .zano else {
            return nil
        }

        return ZanoAdapter.address(accountType: account.type)
    }
}

extension ZanoPlugin: PaymentCapability {}
