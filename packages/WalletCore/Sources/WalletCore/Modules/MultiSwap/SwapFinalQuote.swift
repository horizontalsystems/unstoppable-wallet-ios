import Foundation
import MarketKit

open class SwapFinalQuote {
    private let expectedBuyAmount: Decimal
    private let slippage: Decimal?
    public let recipient: String?
    public let estimatedTime: TimeInterval?
    public private(set) var transactionError: Error?

    public let toAddress: String
    public private(set) var depositAddress: String?
    public private(set) var depositMemo: String?
    public let providerSwapId: String?
    public var refundAddress: String?
    public var minAmountOut: Decimal?
    /// The amount the route was previewed for, when the provider says: it can be lower than the entered one, and is
    /// then what the confirmation shows and what is sent.
    public var sellAmount: Decimal?
    /// Set by the provider from the route: the send handler offers the MEV toggle only when true.
    public let mevProtectionAllowed: Bool
    /// Provider-private state carried from the preview to `IMultiSwapProvider.commit(finalQuote:)`;
    /// cleared once the preview is committed so the same token can never be committed twice.
    var providerContext: AnyObject?
    /// Built against a stand-in deposit (USwap's `stubDepositAddress`) purely for the fee row: the
    /// payload targets an address that must never receive funds, so `executable(tokenIn:)` refuses
    /// to hand it out. `canSwap` stays true — the slide button shows and commit rebuilds the quote.
    var isEstimateOnly = false

    public init(
        expectedBuyAmount: Decimal,
        slippage: Decimal?,
        recipient: String?,
        estimatedTime: TimeInterval? = nil,
        transactionError: Error?,
        toAddress: String,
        depositAddress: String? = nil,
        providerSwapId: String? = nil,
        refundAddress: String? = nil,
        minAmountOut: Decimal? = nil,
        mevProtectionAllowed: Bool = false
    ) {
        self.expectedBuyAmount = expectedBuyAmount
        self.slippage = slippage
        self.recipient = recipient
        self.estimatedTime = estimatedTime
        self.transactionError = transactionError
        self.toAddress = toAddress
        self.depositAddress = depositAddress
        self.providerSwapId = providerSwapId
        self.refundAddress = refundAddress
        self.minAmountOut = minAmountOut
        self.mevProtectionAllowed = mevProtectionAllowed
    }

    public var amountOut: Decimal {
        expectedBuyAmount
    }

    /// Display metadata only; executable payloads retain their original address and memo.
    func setDeposit(address: String?, memo: String?) {
        depositAddress = address.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        depositMemo = memo.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    /// server-enforced floor when the provider reports one, slippage estimate otherwise
    var guaranteedAmountOut: Decimal? {
        guard let slippage else {
            return nil
        }

        return minAmountOut ?? amountOut * (1 - slippage / 100)
    }

    open var feeData: FeeData? {
        nil
    }

    open var canSwap: Bool {
        transactionError == nil
    }

    public final func executable(tokenIn: Token) -> ISwapExecutable {
        isEstimateOnly ? UnsupportedExecutable() : buildExecutable(tokenIn: tokenIn)
    }

    open func buildExecutable(tokenIn _: Token) -> ISwapExecutable {
        UnsupportedExecutable()
    }

    open func feeFields(baseToken _: Token, currency _: Currency, baseTokenRate _: Decimal?) -> [SendField] {
        []
    }

    open func cautions(baseToken: Token) -> [CautionNew] {
        var cautions = [CautionNew]()

        if let transactionError, let caution = caution(transactionError: transactionError, baseToken: baseToken) {
            cautions.append(caution)
        }

        return cautions
    }

    open func caution(transactionError _: Error, baseToken _: Token) -> CautionNew? {
        nil
    }

    open func fields(tokenIn: Token, tokenOut: Token, baseToken _: Token, currency _: Currency, tokenInRate _: Decimal?, tokenOutRate _: Decimal?, baseTokenRate _: Decimal?) -> [SendField] {
        var fields = [SendField]()

        if let slippage {
            if let guaranteedAmountOut, let minRecieve = SendField.minRecieve(token: tokenOut, value: guaranteedAmountOut) {
                fields.append(minRecieve)
            }

            if let slippage = SendField.slippage(slippage) {
                fields.append(slippage)
            }
        }

        if let recipient {
            fields.append(.recipient(recipient, blockchainType: tokenOut.blockchainType))
        }

        if let depositAddress, !depositAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(.recipient(title: "swap.deposit_address".localized, value: depositAddress, copyable: true, blockchainType: tokenIn.blockchainType))
        }
        if let depositMemo {
            fields.append(.hex(title: "swap.deposit_memo".localized, value: depositMemo))
        }

        // Single route on the confirm screen: no baseline. Shown only with an estimate, always in Jacob.
        if let timeState = MultiSwapViewModel.timeState(for: estimatedTime, baseline: nil) {
            fields.append(.simpleValue(
                title: ComponentInformedTitle("swap.swapped_time".localized, info: .swapTime),
                value: ComponentText(text: MultiSwapQuotesView.string(time: timeState.value), colorStyle: .warning)
            ))
        }

        return fields
    }
}
