import Foundation
import MarketKit
import WalletCore

extension MoneroPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapMoneroFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .monero else {
            return nil
        }

        return MoneroAdapter.address(accountType: account.type)
    }
}

extension MoneroPlugin: PaymentCapability {}
