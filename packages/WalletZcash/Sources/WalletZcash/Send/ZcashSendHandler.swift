import Foundation
import MarketKit
import WalletCore
import ZODLSwiftWalletSDK

class ZcashSendHandler: SendHandler {
    override class func instance(sendData: WalletCore.SendData) -> ISendHandler? {
        if let payload = sendData.zcashPayload {
            return instance(amount: payload.amount, recipient: payload.recipient, memo: payload.memo)
        }
        if let payload = sendData.zcashResendPayload {
            return instance(amount: payload.amount, recipient: payload.recipient, memo: payload.memo, initialTransactionSettings: payload.initialTransactionSettings)
        }
        return nil
    }

    private let token: Token
    private let amount: Decimal
    private let recipient: Recipient
    private let memo: String?
    let initialTransactionSettings: InitialTransactionSettings?
    private var adapter: ZcashAdapter
    /// a Private Send or Cross Pay deposit must go out exactly as the order asks
    var allowsAmountAdjustment = true

    init(token: Token, amount: Decimal, recipient: Recipient, memo: String?, adapter: ZcashAdapter, initialTransactionSettings: InitialTransactionSettings? = nil) {
        self.token = token
        self.amount = amount
        self.recipient = recipient
        self.memo = memo
        self.adapter = adapter
        self.initialTransactionSettings = initialTransactionSettings
    }
}

extension ZcashSendHandler: ISendHandler {
    var baseToken: Token {
        token
    }

    func sendData(transactionSettings: TransactionSettings?) async throws -> ISendData {
        let memoText = memo.flatMap { try? Memo(string: $0) }
        let zip317MarginalFee = transactionSettings?.zcashZip317MarginalFee ?? ZcashAdapter.defaultZip317MarginalFee

        var transactionError: Error?
        var proposal: Proposal?
        var paidAmount = amount
        do {
            // The whole balance as the amount leaves nothing for the fee: it asks for everything that can be sent.
            // A deposit that must go out exact is proposed as given and fails when the balance cannot fund it.
            if Self.sendsWholeBalance(amount: amount, sendableBalance: adapter.sendableBalance, allowsAmountAdjustment: allowsAmountAdjustment) {
                let resolved = try await adapter.maxSendProposal(address: recipient, memo: memoText)
                proposal = resolved.proposal
                paidAmount = resolved.amount.decimalValue.decimalValue
            } else {
                proposal = try await adapter.sendProposal(
                    amount: amount,
                    address: recipient,
                    memo: memoText,
                    zip317MarginalFee: zip317MarginalFee
                )
            }
        } catch {
            transactionError = error
        }

        // A deposit goes out without the seed, so it cannot spend post-quantum funds: the private funds alone
        // must cover it. Refused here, before the order is made, and not when the transaction is created.
        if Self.refusesPublicFunds(allowsAmountAdjustment: allowsAmountAdjustment, spendsPublicFunds: proposal?.spendsTransparentFunds ?? false) {
            proposal = nil
            transactionError = ZcashWalletError.insufficientFunds
        }

        return SendData(
            token: token,
            amount: paidAmount,
            recipient: recipient,
            memo: memo,
            transactionError: transactionError,
            proposal: proposal,
            zip317MarginalFee: zip317MarginalFee,
            amountAdjusted: paidAmount != amount
        )
    }

    func send(data: ISendData) async throws {
        guard let data = data as? SendData, let proposal = data.proposal else {
            throw SendError.invalidData
        }

        // the confirmation showed the public-funds warning for exactly these proposals
        try await adapter.send(proposal: proposal, zip317MarginalFee: data.zip317MarginalFee, allowsQuantumSafe: data.spendsPublicFunds)
    }
}

extension ZcashSendHandler {
    class SendData: ISendData {
        private let token: Token
        let amount: Decimal
        let recipient: Recipient
        let memo: String?
        var transactionError: Error?
        let proposal: Proposal?
        let zip317MarginalFee: Zatoshi
        /// Sending the whole balance took the fee out of the entered amount: a deposit that must go out exact refuses it
        let amountAdjusted: Bool

        init(
            token: Token, amount: Decimal, recipient: Recipient, memo: String?, transactionError: Error?, proposal: Proposal?, zip317MarginalFee: Zatoshi,
            amountAdjusted: Bool = false
        ) {
            self.token = token
            self.amount = amount
            self.recipient = recipient
            self.memo = memo
            self.transactionError = transactionError
            self.proposal = proposal
            self.zip317MarginalFee = zip317MarginalFee
            self.amountAdjusted = amountAdjusted
        }

        var feeData: FeeData? {
            .zcash(fee: proposal?.totalFeeRequired().decimalValue.decimalValue)
        }

        var canSend: Bool {
            proposal != nil && transactionError == nil
        }

        /// A payment proposal spends transparent outputs only when the private funds do not cover it and it
        /// draws on the post-quantum ones, which are public on the blockchain.
        var spendsPublicFunds: Bool {
            proposal?.spendsTransparentFunds ?? false
        }

        var rateCoins: [Coin] {
            [token.coin]
        }

        /// Protocol member (default []) so a decorating handler's data can render the ZIP-317 row.
        func feeFields(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendField] {
            UtxoSendHelper.feeFields(
                fee: proposal?.totalFeeRequired().decimalValue.decimalValue,
                feeToken: baseToken,
                currency: currency,
                feeTokenRate: rates[baseToken.coin.uid],
                identifier: TestTags.confirmNetworkFee
            )
        }

        func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
            var cautions = [CautionNew]()

            if let transactionError {
                cautions.append(ZcashSendHelper.caution(transactionError: transactionError, feeToken: baseToken))
            } else if spendsPublicFunds {
                cautions.append(ZcashSendHelper.publicFundsCaution)
            }

            return cautions
        }

        func flowSection(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> SendDataSection {
            let appValue = AppValue(token: baseToken, value: amount)
            let rate = rates[baseToken.coin.uid]

            let from = SendField.amount(
                token: baseToken,
                appValueType: .regular(appValue: appValue),
                currencyValue: rate.map { CurrencyValue(currency: currency, value: $0 * amount) },
                identifier: TestTags.confirmAmount
            )

            let to = SendField.address(
                value: recipient.stringEncoded,
                blockchainType: .zcash,
                identifier: TestTags.confirmRecipient
            )

            return .init([from, to], isFlow: true)
        }

        func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
            var fields = [SendField]()

            if let memo {
                fields.append(.simpleValue(title: "send.confirmation.memo".localized, value: memo))
            }

            var feeFields = [SendField]()
            if let proposal {
                let fee = proposal.totalFeeRequired().decimalValue.decimalValue
                let appValue = AppValue(token: baseToken, value: fee)
                let currencyValue = rates[baseToken.coin.uid].map { CurrencyValue(currency: currency, value: fee * $0) }

                feeFields.append(
                    .fee(
                        title: ComponentInformedTitle("fee_settings.network_fee".localized, info: .fee),
                        amountData: .init(appValue: appValue, currencyValue: currencyValue),
                        identifier: TestTags.confirmNetworkFee
                    )
                )
            }

            return [
                flowSection(baseToken: baseToken, currency: currency, rates: rates),
                .init(fields + feeFields, isMain: false),
            ]
        }
    }
}

extension ZcashSendHandler: IAmountAdjustingSendHandler {
    /// The entered amount is replaced by the most the balance funds only when it is the whole balance, as the
    /// form's Max enters it, and the caller lets the amount change. An amount above the balance is not one:
    /// a balance that fell below an exact payment fails it for want of funds and does not send what is left.
    static func sendsWholeBalance(amount: Decimal, sendableBalance: Decimal, allowsAmountAdjustment: Bool) -> Bool {
        allowsAmountAdjustment && amount == sendableBalance
    }

    /// A caller that needs the amount exact is a deposit of a swap or a private payment. Those do not spend
    /// post-quantum funds.
    static func refusesPublicFunds(allowsAmountAdjustment: Bool, spendsPublicFunds: Bool) -> Bool {
        !allowsAmountAdjustment && spendsPublicFunds
    }
}

extension ZcashSendHandler: ISendHandlerRefCapturing {
    /// Same broadcast path as `send`, returning the txid. Empty string = submitted but id unknown
    /// (resubmit path) — caller falls back to provider-side tracking.
    func sendCapturingRef(data: ISendData) async throws -> String {
        guard let data = data as? SendData, let proposal = data.proposal else {
            throw SendError.invalidData
        }

        let txId = try await adapter.send(proposal: proposal, zip317MarginalFee: data.zip317MarginalFee)
        // a CrossPay / Private Send deposit: the next one names a new unified address
        ZcashSwapAddresses.forgetUnifiedAddresses()
        return txId ?? ""
    }
}

extension ZcashSendHandler {
    enum SendError: Error {
        case invalidData
    }
}

extension ZcashSendHandler {
    static func instance(amount: Decimal, recipient: Recipient, memo: String?, initialTransactionSettings: InitialTransactionSettings? = nil) -> ZcashSendHandler? {
        let plugin = ZcashPlugin.shared
        guard let token = try? plugin.coinManager.token(query: .init(blockchainType: .zcash, tokenType: .native)), let adapter = plugin.adapterManager.adapter(for: token) as? ZcashAdapter else {
            return nil
        }

        return ZcashSendHandler(
            token: token,
            amount: amount,
            recipient: recipient,
            memo: memo,
            adapter: adapter,
            initialTransactionSettings: initialTransactionSettings
        )
    }
}
