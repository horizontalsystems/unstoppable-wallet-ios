import Foundation
import MarketKit
import NearKit
import WalletCore

class NearSendHandler: SendHandler {
    override class func instance(sendData: WalletCore.SendData) -> ISendHandler? {
        guard let payload = sendData.nearPayload else { return nil }
        return instance(token: payload.token, amount: payload.amount, address: payload.address, memo: payload.memo)
    }

    /// asked at send time only; the signer it returns holds no key material
    private let signerProvider: () throws -> any NearKit.ISigner
    private let token: Token
    let baseToken: Token
    private let adapter: ISendNearAdapter & IBalanceAdapter
    private let amount: Decimal
    private let address: String
    private let memo: String?
    /// a Private Send or Cross Pay deposit must go out exactly as the order asks
    var allowsAmountAdjustment = true

    init(signerProvider: @escaping () throws -> any NearKit.ISigner, token: Token, baseToken: Token, adapter: ISendNearAdapter & IBalanceAdapter, amount: Decimal, address: String, memo: String?) {
        self.signerProvider = signerProvider
        self.token = token
        self.baseToken = baseToken
        self.adapter = adapter
        self.amount = amount
        self.address = address
        self.memo = memo
    }
}

extension NearSendHandler: ISendHandler {
    /// refreshed on the shared timer: a storage deposit or the receiver's existence can change meanwhile
    var expirationDuration: Int? {
        nil
    }

    func sendData(transactionSettings _: TransactionSettings?) async throws -> ISendData {
        var amount = amount
        var result = await estimation(amount: amount)

        // "Max" sends the whole spendable balance, as on most chains (Tron, EVM, Solana): once the
        // receiver's estimate is known, the amount becomes the balance net of what this transfer
        // needs up front, far less for a named or existing account than for a new one (Android
        // `SendTransactionServiceNear.maxSendableAmount`)
        if allowsAmountAdjustment, token.type.isNative, amount == adapter.availableNear, let estimate = result.estimate {
            let maxAmount = adapter.availableNear - (estimate.requiredNear - amount)
            if maxAmount > 0, maxAmount != amount {
                amount = maxAmount
                result = await estimation(amount: amount)
            }
        }

        return SendData(
            token: token,
            amount: amount,
            address: address,
            memo: memo,
            estimate: result.estimate,
            fee: result.estimate?.fee ?? adapter.fee,
            transactionError: result.transactionError,
            previousTransactionPending: !adapter.pendingTransactionHashes.isEmpty,
            amountAdjusted: amount != self.amount
        )
    }

    func send(data: ISendData) async throws {
        _ = try await sendCapturingRef(data: data)
    }

    private func estimation(amount: Decimal) async -> NearSendHelper.Estimation {
        await NearSendHelper.estimation(
            adapter: adapter, token: token, amount: amount, address: address, memo: memo,
            tokenBalance: adapter.balanceData.available
        )
    }
}

extension NearSendHandler: IAmountAdjustingSendHandler {}

extension NearSendHandler: ISendHandlerRefCapturing {
    /// Same broadcast path as `send`, returning the on-chain tx hash. The estimate is the one the
    /// confirmation showed, so a token's storage deposit that changed since is refused by the kit.
    func sendCapturingRef(data: ISendData) async throws -> String {
        guard let data = data as? SendData, let estimate = data.estimate else {
            throw SendError.invalidData
        }

        let signer = try signerProvider()

        return try await NearSendHelper.send(adapter: adapter, amount: data.amount, address: data.address, memo: data.memo, estimate: estimate, signer: signer)
    }
}

extension NearSendHandler {
    class SendData: ISendData {
        let token: Token
        let amount: Decimal
        let address: String
        let memo: String?
        let estimate: NearSendEstimate?
        private let fee: Decimal
        private let transactionError: Error?
        private let previousTransactionPending: Bool
        /// "Max" took the fee out of the entered amount: a deposit that must go out exact refuses it
        let amountAdjusted: Bool

        init(
            token: Token, amount: Decimal, address: String, memo: String?, estimate: NearSendEstimate?, fee: Decimal, transactionError: Error?,
            previousTransactionPending: Bool, amountAdjusted: Bool = false
        ) {
            self.token = token
            self.amount = amount
            self.address = address
            self.memo = memo
            self.estimate = estimate
            self.fee = fee
            self.transactionError = transactionError
            self.previousTransactionPending = previousTransactionPending
            self.amountAdjusted = amountAdjusted
        }

        var feeData: FeeData? {
            nil
        }

        /// the pending warning does not block, as on Android
        var canSend: Bool {
            transactionError == nil && estimate != nil
        }

        var rateCoins: [Coin] {
            [token.coin]
        }

        func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
            var cautions = [CautionNew]()

            if let transactionError {
                cautions.append(NearSendHelper.caution(transactionError: transactionError, feeToken: baseToken))
            }

            if previousTransactionPending {
                cautions.append(NearSendHelper.pendingCaution())
            }

            return cautions
        }

        func flowSection(baseToken _: Token, currency: Currency, rates: [String: Decimal]) -> SendDataSection {
            .init([
                .amount(
                    token: token,
                    appValueType: .regular(appValue: AppValue(token: token, value: amount)),
                    currencyValue: rates[token.coin.uid].map { CurrencyValue(currency: currency, value: $0 * amount) },
                    identifier: TestTags.confirmAmount
                ),
                .address(
                    value: address,
                    blockchainType: .near,
                    identifier: TestTags.confirmRecipient
                ),
            ], isFlow: true)
        }

        func fields(baseToken _: Token, currency _: Currency, rates _: [String: Decimal]) -> [SendField] {
            var fields = [SendField]()

            if let memo {
                fields.append(.simpleValue(title: .memo, value: memo))
            }

            return fields
        }

        func feeFields(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendField] {
            NearSendHelper.feeFields(fee: fee, storageDeposit: estimate?.storageDeposit, feeToken: baseToken, currency: currency, feeTokenRate: rates[baseToken.coin.uid], identifier: TestTags.confirmNetworkFee)
        }

        func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
            let flow = flowSection(baseToken: baseToken, currency: currency, rates: rates)
            let fields = fields(baseToken: baseToken, currency: currency, rates: rates)
            let feeFields = feeFields(baseToken: baseToken, currency: currency, rates: rates)

            return [flow, .init(fields + feeFields, isMain: false)]
        }
    }
}

extension NearSendHandler {
    enum SendError: Error {
        case invalidData
    }
}

extension NearSendHandler {
    static func instance(token: Token, amount: Decimal, address: String, memo: String?) -> NearSendHandler? {
        guard let baseToken = try? NearPlugin.shared.coinManager.token(query: .init(blockchainType: .near, tokenType: .native)), let adapter = NearPlugin.shared.adapterManager.adapter(for: token) as? ISendNearAdapter & IBalanceAdapter,
              let account = NearPlugin.shared.accountManager.activeAccount,
              NearKeyRefs.key(accountType: account.type) != nil
        else {
            return nil
        }

        let kitManager = NearPlugin.shared.kitManager

        return NearSendHandler(
            signerProvider: { try kitManager.signer(account: account) },
            token: token,
            baseToken: baseToken,
            adapter: adapter,
            amount: amount,
            address: address,
            memo: memo
        )
    }
}
