import Foundation
import MarketKit
import StellarKit
import stellarsdk
import WalletCore

class StellarSendHandler: SendHandler {
    override class func instance(sendData: WalletCore.SendData) -> ISendHandler? {
        guard let payload = sendData.stellarPayload else { return nil }
        return instance(data: payload.data, token: payload.token, memo: payload.memo)
    }

    private let stellarKit: StellarKit.Kit
    /// asked at send time only; the signer it returns holds no key material
    private let signerProvider: () throws -> any StellarKit.ISigner
    private let token: Token
    let baseToken: Token
    private let data: StellarSendData
    private let memo: String?

    init(stellarKit: StellarKit.Kit, signerProvider: @escaping () throws -> any StellarKit.ISigner, token: Token, baseToken: Token, data: StellarSendData, memo: String?) {
        self.stellarKit = stellarKit
        self.signerProvider = signerProvider
        self.token = token
        self.baseToken = baseToken
        self.data = data
        self.memo = memo
    }
}

extension StellarSendHandler: ISendHandler {
    var expirationDuration: Int? {
        nil
    }

    func sendData(transactionSettings _: TransactionSettings?) async throws -> ISendData {
        // Known before any check, so the fee row stays even when the send is refused (as XRP and Android)
        let fee: Decimal? = try? await stellarKit.baseFee()
        var transactionError: Error?
        var operations: [stellarsdk.Operation]?

        var data = data

        do {
            switch data {
            case let .payment(asset, amount, accountId):
                let result = try await StellarSendHelper.preparePayment(
                    asset: asset,
                    amount: amount,
                    adjustNativeBalance: true,
                    accountId: accountId,
                    stellarKit: stellarKit
                )
                operations = result.operations

                if result.adjustedAmount != amount {
                    data = .payment(asset: asset, amount: result.adjustedAmount, accountId: accountId)
                }
            case let .changeTrust(asset, limit):
                let baseFee = try await stellarKit.baseFee()
                let stellarBalance = stellarKit.account?.assetBalanceMap[.native]?.balance ?? 0

                guard stellarBalance >= baseFee else {
                    throw StellarSendHelper.TransactionError.insufficientStellarBalance(balance: stellarBalance)
                }

                let operation = try stellarKit.changeTrustOperation(asset: asset, limit: limit)
                operations = [operation]
            }
        } catch {
            transactionError = error
        }

        return SendData(
            token: token,
            data: data,
            memo: memo,
            fee: fee,
            transactionError: transactionError,
            operations: operations
        )
    }

    func send(data: ISendData) async throws {
        _ = try await sendCapturingRef(data: data)
    }
}

extension StellarSendHandler: ISendHandlerRefCapturing {
    /// Same broadcast path as `send`, returning the on-chain tx hash.
    func sendCapturingRef(data: ISendData) async throws -> String {
        guard let data = data as? SendData, let operations = data.operations else {
            throw StellarSendHelper.SendError.noStellarKit
        }

        let memo = data.memo.map { Memo.text($0) } ?? Memo.none

        let signer = try signerProvider()

        return try await StellarSendHelper.send(
            operations: operations,
            memo: memo,
            signer: signer
        )
    }
}

extension StellarSendHandler {
    class SendData: ISendData {
        private let token: Token
        private let data: StellarSendData
        let memo: String?
        private let fee: Decimal?
        private let transactionError: Error?
        let operations: [stellarsdk.Operation]?

        init(token: Token, data: StellarSendData, memo: String?, fee: Decimal?, transactionError: Error?, operations: [stellarsdk.Operation]?) {
            self.token = token
            self.data = data
            self.memo = memo
            self.fee = fee
            self.transactionError = transactionError
            self.operations = operations
        }

        var feeData: FeeData? {
            nil
        }

        var canSend: Bool {
            transactionError == nil
        }

        /// An amount below the create-account minimum needs new input, not a refresh: a disabled
        /// Send, as on Android. Every other error keeps Refresh
        var sendButtonTitle: ActionTitle? {
            if case .belowMinimumFirstDeposit = transactionError as? StellarSendHelper.TransactionError {
                return .send
            }
            return nil
        }

        var rateCoins: [Coin] {
            [token.coin]
        }

        func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
            guard let transactionError else {
                return []
            }

            return [StellarSendHelper.caution(transactionError: transactionError, feeToken: baseToken)]
        }

        func flowSection(baseToken _: Token, currency: Currency, rates: [String: Decimal]) -> SendDataSection {
            switch data {
            case let .payment(_, amount, accountId):
                return .init([
                    .amount(
                        token: token,
                        appValueType: .regular(appValue: AppValue(token: token, value: amount)),
                        currencyValue: rates[token.coin.uid].map { CurrencyValue(currency: currency, value: $0 * amount) },
                        identifier: TestTags.confirmAmount
                    ),
                    .address(
                        value: accountId,
                        blockchainType: .stellar,
                        identifier: TestTags.confirmRecipient
                    ),
                ], isFlow: true)
            case let .changeTrust(asset, limit):
                let appValue = AppValue(token: token, value: limit)
                return .init([
                    .amount(
                        token: token,
                        appValueType: appValue.isMaxValue ? .infinity(code: appValue.code) : .regular(appValue: appValue),
                        currencyValue: appValue.isMaxValue ? nil : rates[token.coin.uid].map { CurrencyValue(currency: currency, value: $0 * limit) }
                    ),
                    .address(
                        value: asset.issuer ?? "",
                        blockchainType: .stellar
                    ),
                ], isFlow: true)
            }
        }

        func feeFields(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendField] {
            StellarSendHelper.feeFields(fee: fee, feeToken: baseToken, currency: currency, feeTokenRate: rates[baseToken.coin.uid], identifier: TestTags.confirmNetworkFee)
        }

        func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
            let flow = flowSection(baseToken: baseToken, currency: currency, rates: rates)
            var fields = [SendField]()

            if let memo {
                fields.append(.simpleValue(title: .memo, value: memo))
            }

            let feeFields = feeFields(baseToken: baseToken, currency: currency, rates: rates)

            return [flow, .init(fields + feeFields, isMain: false)].compactMap { $0 }
        }
    }
}

extension StellarSendHandler {
    static func instance(data: StellarSendData, token: Token, memo: String?) -> StellarSendHandler? {
        let plugin = StellarPlugin.shared

        guard let baseToken = try? plugin.coinManager.token(query: .init(blockchainType: .stellar, tokenType: .native)), let stellarKit = plugin.kitManager.stellarKit, let account = plugin.accountManager.activeAccount, StellarKeyRefs.key(accountType: account.type) != nil else {
            return nil
        }

        let kitManager = plugin.kitManager

        return StellarSendHandler(
            stellarKit: stellarKit,
            signerProvider: { try kitManager.signer(account: account) },
            token: token,
            baseToken: baseToken,
            data: data,
            memo: memo
        )
    }
}
