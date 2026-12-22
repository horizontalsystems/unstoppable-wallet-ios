import Foundation
import MarketKit
import MoneroKit
import WalletCore

final class USwapMoneroFinalQuoteBuilder: USwapFinalQuoteBuilder {
    private let adapterManager: AdapterManager

    init(adapterManager: AdapterManager) {
        self.adapterManager = adapterManager
    }

    func supports(input: USwapFinalQuoteFactory.Input) -> Bool {
        input.tokenIn.blockchainType == .monero
    }

    func build(input: USwapFinalQuoteFactory.Input) async throws -> SwapFinalQuote {
        guard let adapter = adapterManager.adapter(for: input.tokenIn) as? MoneroAdapter else {
            throw MoneroSwapQuoteError.noMoneroAdapter
        }
        guard let deposit = input.deposit else {
            throw USwapMultiSwapProvider.SwapError.noTransactionData
        }

        // Thrown, not folded into `transactionError`: a Monero memo never leaves this device — the
        // adapter hands it to MoneroKit, which stores it as a wallet user note against the tx id
        // (MONERO_Wallet_setUserNote), so the provider can never read the identifier it needs to
        // match this deposit. Same for a destination tag or an unknown attachment kind. A deposit
        // that silently loses it is unrecoverable.
        let memo = try USwapMultiSwapApi.Attachment.memo(
            deposit.attachment,
            memoType: input.tokenIn.blockchainType.memoType
        )

        var amount = Self.amount(input: input, available: adapter.balanceData.available)
        let priority = input.transactionSettings?.moneroPriority ?? .default
        var fee: Decimal?
        var transactionError: Error?

        do {
            // The adapter is looked up again on every try: a node switch replaces it, and the one taken above is
            // then a stopped adapter whose wallet never opens. The amount is decided from the balance of the adapter
            // that gave the fee, so that "send all" is never carried over to a wallet reporting another balance.
            let (estimatedFee, available, estimatedAmount) = try await MoneroWalletOpenWait.run {
                let current = adapter.current(adapterManager: adapterManager)
                let currentAvailable = current.balanceData.available
                let currentAmount = Self.amount(input: input, available: currentAvailable)
                let currentFee = try current.estimateFee(
                    amount: currentAmount,
                    address: deposit.address,
                    priority: priority
                )

                return (currentFee, currentAvailable, currentAmount)
            }

            amount = estimatedAmount
            fee = estimatedFee
            if input.amountIn + estimatedFee > available {
                throw MoneroKit.MoneroCoreError.insufficientFunds(available.description)
            }
        } catch {
            transactionError = error
        }

        return MoneroSwapFinalQuote(
            amountIn: input.amountIn,
            expectedAmountOut: input.response.expectedBuyAmount,
            recipient: input.recipient,
            slippage: input.slippage,
            estimatedTime: input.response.estimatedTime,
            amount: amount,
            address: deposit.address,
            memo: memo,
            token: input.tokenIn,
            priority: priority,
            fee: fee,
            transactionError: transactionError,
            toAddress: input.destinationAddress,
            depositAddress: input.response.execution?.depositAddress,
            providerSwapId: input.providerSwapId
        )
    }

    /// The whole balance is sent as "all", which lets the wallet take the fee out of it.
    private static func amount(input: USwapFinalQuoteFactory.Input, available: Decimal) -> MoneroSendAmount {
        available == input.amountIn ? .all(input.amountIn) : .value(input.amountIn)
    }
}
