
import EvmKit
import Foundation
import MarketKit
import TronKit

public class TronSwapFinalQuote: SwapFinalQuote {
    private let amountIn: Decimal
    let createdTransaction: CreatedTransactionResponse?
    // transfer built locally for a USwap transfer route or a vault deposit; a server transaction is never used for these
    let transfer: TronTransferExecution?
    let transferIntent: TronTransferIntent?
    private let fees: [Fee]

    public init(
        amountIn: Decimal,
        expectedAmountOut: Decimal,
        recipient: String?,
        slippage: Decimal?,
        estimatedTime: TimeInterval? = nil,
        createdTransaction: CreatedTransactionResponse?,
        transfer: TronTransferExecution? = nil,
        transferIntent: TronTransferIntent? = nil,
        fees: [Fee],
        transactionError: Error?,
        toAddress: String,
        depositAddress: String? = nil,
        providerSwapId: String? = nil
    ) {
        self.amountIn = amountIn
        self.createdTransaction = createdTransaction
        self.transfer = transfer
        self.transferIntent = transferIntent
        self.fees = fees

        super.init(
            expectedBuyAmount: expectedAmountOut,
            slippage: slippage,
            recipient: recipient,
            estimatedTime: estimatedTime,
            transactionError: transactionError,
            toAddress: toAddress,
            depositAddress: depositAddress,
            providerSwapId: providerSwapId
        )
    }

    override public var feeData: FeeData? {
        .tron(fees: fees)
    }

    private var kind: TronExecutable.Kind? {
        if let createdTransaction {
            return .created(createdTransaction)
        }
        if let transfer {
            return .transfer(transfer)
        }
        return nil
    }

    override public var canSwap: Bool {
        super.canSwap && kind != nil
    }

    override public func buildExecutable(tokenIn: Token) -> ISwapExecutable {
        TronExecutable(kind: kind, transferIntent: transferIntent, token: tokenIn)
    }

    override public func caution(transactionError: Error, baseToken: Token) -> CautionNew? {
        TronSendHelper.caution(transactionError: transactionError, feeToken: baseToken)
    }

    override public func feeFields(baseToken: Token, currency: Currency, baseTokenRate: Decimal?) -> [SendField] {
        TronSendHelper.feeFields(baseToken: baseToken, totalFees: fees.calculateTotalFees(), fees: fees, currency: currency, feeTokenRate: baseTokenRate)
    }
}
