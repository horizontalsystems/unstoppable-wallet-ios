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

        // Always an exact value, never "all": the provider was told `amountIn`, and a sweep would send that minus its
        // fee. An amount the balance cannot pay with its fee reserve reaches this point already lowered by
        // `sellAmount(tokenIn:amountIn:transactionSettings:)`.
        let amount = MoneroSendAmount.value(input.amountIn)
        let priority = input.transactionSettings?.moneroPriority ?? .default
        var fee: Decimal?
        var transactionError: Error?

        do {
            // The adapter is looked up again on every try: a node switch replaces it, and the one taken above is
            // then a stopped adapter whose wallet never opens.
            let (estimatedFee, funds) = try await MoneroWalletOpenWait.run {
                let current = adapter.current(adapterManager: adapterManager)
                let currentFee = try current.estimateFee(amount: amount, address: deposit.address, priority: priority)

                return try (currentFee, Self.funds(adapter: current, amount: amount, address: deposit.address, priority: priority))
            }

            fee = estimatedFee
            try MoneroSwapAmount.checkFunds(amount: input.amountIn, reserve: funds.reserve, available: funds.available)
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
}

extension USwapMoneroFinalQuoteBuilder {
    /// The fee reserve of a transfer from the adapter's wallet, and the balance, which is read last, from the adapter
    /// that gave the reserve: the calls before it can wait seconds for the wallet, and funds that arrived meanwhile
    /// count. The wallet's estimate depends on neither the address nor the amount.
    private static func funds(adapter: MoneroAdapter, amount: MoneroSendAmount, address: String, priority: SendPriority) throws -> (reserve: Decimal, available: Decimal) {
        let fee = try adapter.estimateFee(amount: amount, address: address, priority: MoneroSwapAmount.reservePriority(priority))
        let outputs = try adapter.unspentOutputs().filter(\.spendable).count

        return (MoneroSwapAmount.feeReserve(fee: fee, outputs: outputs), adapter.balanceData.available)
    }
}

extension USwapMoneroFinalQuoteBuilder: USwapSellAmountAdjuster {
    /// An amount the balance cannot pay with its fee reserve, the whole balance included, is previewed for the balance
    /// minus the reserve. A wallet that cannot say what the reserve is (it is not open, or its fee estimate fails) is
    /// an error, thrown before anything is previewed: an amount left as entered would be previewed, and one near the
    /// balance then refused for funds it has.
    func sellAmount(tokenIn: Token, amountIn: Decimal, transactionSettings: TransactionSettings?) async throws -> Decimal? {
        guard tokenIn.blockchainType == .monero, amountIn > 0, let adapter = adapterManager.adapter(for: tokenIn) as? MoneroAdapter else {
            return nil
        }

        let priority = transactionSettings?.moneroPriority ?? .default

        return try await MoneroWalletOpenWait.run { () -> Decimal? in
            let current = adapter.current(adapterManager: adapterManager)

            // the deposit address is not known before the preview, so the wallet's own stands in
            let funds = try Self.funds(adapter: current, amount: .value(amountIn), address: current.receiveAddress.address, priority: priority)

            return MoneroSwapAmount.sellAmount(requested: amountIn, available: funds.available, reserve: funds.reserve)
        }
    }
}
