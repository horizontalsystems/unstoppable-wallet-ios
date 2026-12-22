import Foundation
import MarketKit
import TonKit
import TonSwift
import WalletCore

final class USwapTonFinalQuoteBuilder: USwapFinalQuoteBuilder {
    private let accountManager: AccountManager
    private let adapterManager: AdapterManager
    private let kitManager: TonKitManager
    private let feeCache = TonSwapFeeCache()

    init(accountManager: AccountManager, adapterManager: AdapterManager, kitManager: TonKitManager) {
        self.accountManager = accountManager
        self.adapterManager = adapterManager
        self.kitManager = kitManager
    }

    func supports(input: USwapFinalQuoteFactory.Input) -> Bool {
        input.tokenIn.blockchainType == .ton
    }

    func build(input: USwapFinalQuoteFactory.Input) async throws -> SwapFinalQuote {
        guard let account = accountManager.activeAccount else {
            throw TonSwapQuoteError.noTonAdapter
        }

        if let signable = input.response.execution?.primarySignable, signable.kind == "ton",
           let jsonObject = signable.innerTx
        {
            return try await buildParam(input: input, account: account, jsonObject: jsonObject)
        }

        guard let deposit = input.deposit else {
            throw USwapMultiSwapProvider.SwapError.noTransactionData
        }

        return try await buildTransfer(input: input, account: account, deposit: deposit)
    }

    /// server-built transaction: emulate and sign as is
    private func buildParam(input: USwapFinalQuoteFactory.Input, account: WalletCore.Account, jsonObject: Any) async throws -> SwapFinalQuote {
        let jsonData = try JSONSerialization.data(withJSONObject: jsonObject)
        let transactionParam = try JSONDecoder().decode(SendTransactionParam.self, from: jsonData)

        var transactionError: Error?
        var fee: Decimal?

        do {
            let (publicKey, _) = try TonKitManager.keyPair(accountType: account.type)
            let contract = TonKitManager.contract(publicKey: publicKey)
            let transferData = try TonSendHelper.transferData(
                param: transactionParam,
                contract: contract
            )

            fee = try await emulate(transferData: transferData, contract: contract)
        } catch {
            transactionError = error
        }

        return TonSwapFinalQuote(
            amountIn: input.amountIn,
            expectedAmountOut: input.response.expectedBuyAmount,
            recipient: input.recipient,
            slippage: input.slippage,
            estimatedTime: input.response.estimatedTime,
            transactionParam: transactionParam,
            fee: fee,
            transactionError: transactionError,
            toAddress: input.destinationAddress,
            depositAddress: input.response.execution?.depositAddress,
            providerSwapId: input.providerSwapId
        )
    }

    /// Plain TON / jetton transfer to the deposit (the stub at preview, the real address after commit),
    /// built through the send adapter exactly as the TON send form does; the comment carries the memo.
    private func buildTransfer(input: USwapFinalQuoteFactory.Input, account: WalletCore.Account, deposit: USwapFinalQuoteFactory.Input.Deposit) async throws -> SwapFinalQuote {
        // Thrown, not folded into `transactionError`: only a text memo rides a TON comment; a
        // destination tag or an unknown attachment kind would leave the deposit unmatchable.
        let comment = try USwapMultiSwapApi.Attachment.memo(deposit.attachment, memoType: input.tokenIn.blockchainType.memoType)

        guard let adapter = adapterManager.adapter(for: input.tokenIn) as? ISendTonAdapter else {
            throw TonSwapQuoteError.noTonAdapter
        }

        let recipient = try FriendlyAddress(string: deposit.address)

        var transactionError: Error?
        var fee: Decimal?

        do {
            let (publicKey, _) = try TonKitManager.keyPair(accountType: account.type)
            let contract = TonKitManager.contract(publicKey: publicKey)
            let transferData = try adapter.transferData(
                recipient: recipient,
                amount: .amount(value: input.amountIn),
                comment: comment
            )

            // The real deposit (commit) reuses the fee of the preview just shown: no tonapi.io call may
            // stand between the order's creation and its signing.
            fee = try await emulate(
                transferData: transferData,
                contract: contract,
                cacheKey: .init(token: input.tokenIn, amountIn: input.amountIn),
                reusesCachedFee: !deposit.isStub
            )
        } catch {
            transactionError = error
        }

        return TonSwapFinalQuote(
            amountIn: input.amountIn,
            expectedAmountOut: input.response.expectedBuyAmount,
            recipient: input.recipient,
            slippage: input.slippage,
            estimatedTime: input.response.estimatedTime,
            transactionParam: nil,
            transfer: TonTransferExecution(recipient: recipient, amount: input.amountIn, comment: comment),
            fee: fee,
            transactionError: transactionError,
            toAddress: input.destinationAddress,
            depositAddress: input.response.execution?.depositAddress,
            providerSwapId: input.providerSwapId
        )
    }

    private func emulate(
        transferData: TransferData,
        contract: WalletContract,
        cacheKey: TonSwapFeeCache.Key? = nil,
        reusesCachedFee: Bool = false
    ) async throws -> Decimal {
        let fee: Decimal

        if reusesCachedFee, let cacheKey, let cachedFee = feeCache.fee(key: cacheKey) {
            fee = cachedFee
        } else {
            fee = try await TonSendHelper.emulate(transferData: transferData, contract: contract, converter: nil).fee

            if let cacheKey {
                feeCache.set(fee: fee, key: cacheKey)
            }
        }

        let totalValue = TonSendHelper.totalValue(transferData: transferData)
        let kitFee = TonAdapter.kitAmount(amount: fee)

        // the kit's synced balance, as the send form reads it; a request only while the kit has none yet
        if let balance = kitManager.tonKit?.account?.balance {
            try TonSendHelper.validateBalance(balance: balance, totalValue: totalValue, fee: kitFee)
        } else {
            try await TonSendHelper.validateBalance(address: contract.address(), totalValue: totalValue, fee: kitFee)
        }

        return fee
    }
}
