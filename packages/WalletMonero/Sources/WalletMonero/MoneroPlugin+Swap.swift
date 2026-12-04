import Foundation
import MarketKit
import SwiftUI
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

public extension MoneroPlugin {
    /// The priority screen of a Monero send, for the fee data its send handler and swap quote give.
    func feeSettingsView(transactionService: ITransactionService, feeData: FeeData, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> AnyView? {
        guard let service = transactionService as? MoneroTransactionService, let payload = feeData.moneroPayload else {
            return nil
        }

        return AnyView(
            MoneroFeeSettingsView(
                service: service,
                amount: payload.amount,
                address: payload.address,
                feeToken: feeToken,
                currency: currency,
                feeTokenRate: feeTokenRate
            )
        )
    }
}
