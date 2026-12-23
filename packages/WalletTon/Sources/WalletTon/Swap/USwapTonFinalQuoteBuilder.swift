import BigInt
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

            // A commit (the order exists: it has an id) reuses the fee of the preview just shown when the
            // transfer is the same but for its recipient, so that no tonapi.io call stands between the
            // order's creation and its signing. A preview always estimates, real deposit or stub.
            fee = try await emulate(
                transferData: transferData,
                contract: contract,
                cacheKey: .init(
                    token: input.tokenIn,
                    amountIn: input.amountIn,
                    sender: contract.address().toRaw(),
                    comment: comment
                ),
                isCommit: input.providerSwapId != nil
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
        isCommit: Bool = false
    ) async throws -> Decimal {
        let fee: Decimal

        if isCommit, let cacheKey, let cachedFee = feeCache.fee(key: cacheKey) {
            fee = cachedFee
        } else if isCommit {
            // the order already exists, so a 429 is waited out rather than reported
            fee = try await TonSendHelper.retryingRateLimit {
                try await TonSendHelper.emulate(transferData: transferData, contract: contract, converter: nil).fee
            }
        } else {
            fee = try await TonSendHelper.emulate(transferData: transferData, contract: contract, converter: nil).fee

            if let cacheKey {
                feeCache.set(fee: fee, key: cacheKey)
            }
        }

        let address = try contract.address()
        let totalValue = TonSendHelper.totalValue(transferData: transferData)
        let kitFee = TonAdapter.kitAmount(amount: fee)

        let tonKit = kitManager.tonKit
        // the state before the balance: the kit writes the account first, so a balance read after a synced
        // state is at least as new as that sync. Read once: two reads could straddle a sync that fails.
        let isSynced: Bool
        if case .synced? = tonKit?.syncState {
            isSynced = true
        } else {
            isSynced = false
        }
        let syncedBalance = Self.syncedBalance(
            balance: tonKit?.account?.balance,
            kitAddress: tonKit?.receiveAddress,
            isSynced: isSynced,
            address: address
        )

        // The kit's balance only ever spares the request: it can trail the chain by a few seconds even when
        // synced, so a shortfall is confirmed by a read before the swap is refused.
        if let syncedBalance, syncedBalance >= totalValue + kitFee {
            return fee
        }

        if isCommit {
            // as for the estimate: the order already exists, so a 429 is waited out
            try await TonSendHelper.retryingRateLimit {
                try await TonSendHelper.validateBalance(address: address, totalValue: totalValue, fee: kitFee)
            }
        } else {
            try await TonSendHelper.validateBalance(address: address, totalValue: totalValue, fee: kitFee)
        }

        return fee
    }

    /// The kit's balance, only when it can stand in for a request: the kit keeps its stored account through a
    /// failed or running sync, and it is the active wallet's kit, which may not be the one that signs.
    static func syncedBalance(balance: BigUInt?, kitAddress: TonSwift.Address?, isSynced: Bool, address: TonSwift.Address) -> BigUInt? {
        guard isSynced, let balance, kitAddress == address else {
            return nil
        }

        return balance
    }
}
