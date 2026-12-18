import BigInt
import EvmKit
import MarketKit

struct EvmFeeEstimator {
    static func addingSurcharge(_ surcharge: Int, to limit: Int) throws -> Int {
        let (result, overflow) = limit.addingReportingOverflow(surcharge)
        guard limit >= 0, surcharge >= 0, !overflow else { throw EvmFeeData.FeeError.invalidGas }
        return result
    }

    func estimateFee(evmKitWrapper: EvmKitWrapper, transactionData: TransactionData, gasPriceData: GasPriceData, predefinedGasLimit: Int? = nil) async throws -> EvmFeeData {
        let evmKit = evmKitWrapper.evmKit
        let gasLimit: Int
        let gasPrice = gasPriceData.userDefined

        guard gasPrice.max >= 0 else { throw EvmFeeData.FeeError.invalidGas }
        if let predefinedGasLimit {
            gasLimit = predefinedGasLimit
        } else {
            do {
                gasLimit = try await evmKit.fetchEstimateGas(transactionData: transactionData, gasPrice: gasPrice)
            } catch {
                gasLimit = try await evmKit.fetchEstimateGas(transactionData: transactionData)
            }
        }

        guard gasLimit >= 0 else { throw EvmFeeData.FeeError.invalidGas }
        let txAmount = transactionData.value
        let feeAmount = BigUInt(gasLimit) * BigUInt(gasPrice.max)
        var totalAmount = txAmount + feeAmount

        var l1Fee: BigUInt?

        if let contractAddress = evmKitWrapper.blockchainType.rollupFeeContractAddress {
            let l1FeeProvider = L1FeeProvider.instance(evmKit: evmKit, contractAddress: contractAddress)
            let _l1Fee = try await l1FeeProvider.l1Fee(gasPrice: gasPrice, gasLimit: gasLimit, to: transactionData.to, value: transactionData.value, data: transactionData.input)
            l1Fee = _l1Fee
            totalAmount += _l1Fee
        }

        let evmBalance = evmKit.accountState?.balance ?? 0

        let surchargedGasLimit: Int

        if !transactionData.input.isEmpty, evmBalance > totalAmount {
            let remainingBalance = evmBalance - totalAmount

            var additionalGasLimit = gasLimit / 10

            if remainingBalance < BigUInt(additionalGasLimit) * BigUInt(gasPrice.max) {
                additionalGasLimit = Int((remainingBalance / BigUInt(gasPrice.max)).description) ?? 0
            }

            surchargedGasLimit = try Self.addingSurcharge(additionalGasLimit, to: gasLimit)
        } else {
            surchargedGasLimit = gasLimit
        }

        return .init(gasLimit: gasLimit, surchargedGasLimit: surchargedGasLimit, l1Fee: l1Fee)
    }
}
