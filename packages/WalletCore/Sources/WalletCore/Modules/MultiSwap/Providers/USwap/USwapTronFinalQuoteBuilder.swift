import BigInt
import Foundation
import MarketKit
import ObjectMapper
import TronKit

final class USwapTronFinalQuoteBuilder: USwapFinalQuoteBuilder {
    private let tronKitManager: TronKitManager
    private let adapterManager: AdapterManager

    init(tronKitManager: TronKitManager, adapterManager: AdapterManager) {
        self.tronKitManager = tronKitManager
        self.adapterManager = adapterManager
    }

    func supports(input: USwapFinalQuoteFactory.Input) -> Bool {
        input.tokenIn.blockchainType == .tron
    }

    func build(input: USwapFinalQuoteFactory.Input) async throws -> SwapFinalQuote {
        // Before the server-built branch: a vault deposit is always built here from the vault address and
        // the memo, so an `unsignedTx` on such a route is never signed.
        if case .thorchainDeposit = input.response.execution {
            return try await buildVaultDeposit(input: input)
        }

        if let signable = input.response.execution?.primarySignable, signable.kind == "tron",
           let jsonObject = signable.innerTx as? [String: Any]
        {
            return try await buildCreated(input: input, jsonObject: jsonObject)
        }

        guard let deposit = input.deposit else {
            throw USwapMultiSwapProvider.SwapError.noTransactionData
        }

        return try await buildTransfer(input: input, deposit: deposit)
    }

    /// server-built transaction: estimate and sign as is
    private func buildCreated(input: USwapFinalQuoteFactory.Input, jsonObject: [String: Any]) async throws -> SwapFinalQuote {
        let transaction = try Mapper<CreatedTransactionResponse>().map(JSON: jsonObject)

        var fees: [TronKit.Fee] = []
        var transactionError: Error?

        if let tronKitWrapper = tronKitManager.tronKitWrapper {
            do {
                let result = try await TronSendHelper.estimateFees(
                    createdTransaction: transaction,
                    tronKit: tronKitWrapper.tronKit,
                    tokenIn: input.tokenIn,
                    amountIn: input.amountIn
                )

                fees = result.fees
                transactionError = result.transactionError
            } catch {
                transactionError = error
            }
        }

        return TronSwapFinalQuote(
            amountIn: input.amountIn,
            expectedAmountOut: input.response.expectedBuyAmount,
            recipient: input.recipient,
            slippage: input.slippage,
            estimatedTime: input.response.estimatedTime,
            createdTransaction: transaction,
            transferIntent: transferIntent(input: input),
            fees: fees,
            transactionError: transactionError,
            toAddress: input.destinationAddress,
            depositAddress: input.response.execution?.depositAddress,
            providerSwapId: input.providerSwapId
        )
    }

    /// Plain TRX / TRC-20 transfer to the deposit (the stub at preview, the real address after commit),
    /// built through the send adapter exactly as the Tron send form does.
    private func buildTransfer(input: USwapFinalQuoteFactory.Input, deposit: USwapFinalQuoteFactory.Input.Deposit) async throws -> SwapFinalQuote {
        // Thrown, not folded into `transactionError`: a plain Tron transfer carries no memo, so a text
        // attachment would never reach the provider and the deposit would be unmatchable. Vault deposits,
        // which do carry one, go through `buildVaultDeposit`.
        guard try USwapMultiSwapApi.Attachment.memo(deposit.attachment, memoType: input.tokenIn.blockchainType.memoType) == nil else {
            throw USwapMultiSwapProvider.SwapError.invalidTransactionData
        }

        return try await buildLocal(
            input: input,
            address: TronKit.Address(address: deposit.address),
            memo: nil,
            transferIntent: transferIntent(input: input)
        )
    }

    /// TRX / TRC-20 transfer to a THORChain vault with the route memo in `raw_data.data`.
    private func buildVaultDeposit(input: USwapFinalQuoteFactory.Input) async throws -> SwapFinalQuote {
        let vault = try Self.vaultDeposit(execution: input.response.execution, deposit: input.deposit)

        // No transfer intent: it cannot express a memo, so a broadcaster that rebuilds the transfer from
        // it would send the deposit without one.
        return try await buildLocal(input: input, address: vault.address, memo: vault.memo, transferIntent: nil)
    }

    /// A non-nil `memo` is part of the transaction: it is estimated with it and handed over for sending with it.
    private func buildLocal(
        input: USwapFinalQuoteFactory.Input,
        address: TronKit.Address,
        memo: Data?,
        transferIntent: TronTransferIntent?
    ) async throws -> SwapFinalQuote {
        guard let tronKitWrapper = tronKitManager.tronKitWrapper,
              let adapter = adapterManager.adapter(for: input.tokenIn) as? ISendTronAdapter
        else {
            throw USwapMultiSwapProvider.SwapError.noTronAdapter
        }
        guard let rawAmount = input.tokenIn.rawAmount(input.amountIn) else {
            throw USwapMultiSwapProvider.SwapError.invalidTransactionData
        }

        let tronKit = tronKitWrapper.tronKit
        // the memo is a field of the transaction, not of the contract
        let contract = adapter.contract(amount: rawAmount, address: address, memo: nil)

        var fees: [TronKit.Fee] = []
        var transfer: TronTransferExecution?
        var transactionError: Error?

        do {
            if !input.tokenIn.type.isNative, adapter.balanceData.available < input.amountIn {
                throw TronSendHelper.TransactionError.insufficientTokenBalance(balance: adapter.balanceData.available, token: input.tokenIn)
            }

            let estimatedFees = try await tronKit.estimateFee(contract: contract, memo: memo)

            // an estimate without the memo fee means the memo was not taken into the transaction
            if memo != nil, !estimatedFees.contains(where: \.isMemo) {
                throw USwapMultiSwapProvider.SwapError.invalidTransactionData
            }

            let totalFees = estimatedFees.calculateTotalFees()

            // the amount is the provider's: no max-amount reduction, a shortfall is an error
            var totalAmount = BigUInt(totalFees)
            if input.tokenIn.type.isNative {
                totalAmount += rawAmount
            }

            if tronKit.trxBalance < totalAmount {
                throw TronSendHelper.TransactionError.insufficientBalance(balance: tronKit.trxBalance)
            }

            fees = estimatedFees
            transfer = TronTransferExecution(contract: contract, feeLimit: estimatedFees.feeLimit, memo: memo)
        } catch {
            transactionError = error
        }

        return TronSwapFinalQuote(
            amountIn: input.amountIn,
            expectedAmountOut: input.response.expectedBuyAmount,
            recipient: input.recipient,
            slippage: input.slippage,
            estimatedTime: input.response.estimatedTime,
            createdTransaction: nil,
            transfer: transfer,
            transferIntent: transferIntent,
            fees: fees,
            transactionError: transactionError,
            toAddress: input.destinationAddress,
            depositAddress: input.response.execution?.depositAddress,
            providerSwapId: input.providerSwapId
        )
    }

    private func transferIntent(input: USwapFinalQuoteFactory.Input) -> TronTransferIntent? {
        guard let depositAddress = input.response.execution?.depositAddress,
              case let .eip20(tokenAddress) = input.tokenIn.type,
              let token = try? TronKit.Address(address: tokenAddress),
              let receiver = try? TronKit.Address(address: depositAddress),
              let value = input.tokenIn.rawAmount(input.amountIn)
        else {
            return nil
        }

        return TronTransferIntent(token: token, receiver: receiver, value: value)
    }
}

extension USwapTronFinalQuoteBuilder {
    struct VaultDeposit {
        let address: TronKit.Address
        let memo: Data
    }

    /// THORChain's limit for a memo
    private static let maxVaultMemoBytes = 250

    /// The one place that decides whether a vault deposit may be built. A deposit THORChain cannot match by
    /// its memo strands the funds, so anything unexpected is refused.
    static func vaultDeposit(
        execution: USwapMultiSwapApi.Execution?,
        deposit: USwapFinalQuoteFactory.Input.Deposit?
    ) throws -> VaultDeposit {
        guard case let .thorchainDeposit(_, inboundAddress, memo, delivery) = execution,
              let address = try? TronKit.Address(address: inboundAddress),
              // the address and memo on the screen are the ones sent
              let deposit, !deposit.isStub, deposit.address == inboundAddress, deposit.attachment == .text(memo),
              !memo.isEmpty, memo.utf8.count <= maxVaultMemoBytes,
              // printable ASCII without spaces, as every THORChain memo is
              memo.utf8.allSatisfy({ (0x21 ... 0x7E).contains($0) }),
              // on Tron the deposit is a plain transfer: a route naming a router is not one this builder knows
              !delivery.isMalformed,
              delivery.router?.isEmpty ?? true,
              delivery.shieldedMemoAddress?.isEmpty ?? true
        else {
            throw USwapMultiSwapProvider.SwapError.invalidTransactionData
        }

        return VaultDeposit(address: address, memo: Data(memo.utf8))
    }
}
