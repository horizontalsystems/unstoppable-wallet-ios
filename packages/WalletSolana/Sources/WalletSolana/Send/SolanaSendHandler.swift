import Foundation
import MarketKit
import SolanaKit
import WalletCore

class SolanaSendHandler: SendHandler {
    override class func instance(sendData: WalletCore.SendData) -> ISendHandler? {
        guard let payload = sendData.solanaPayload else { return nil }
        return instance(token: payload.token, amount: payload.amount, address: payload.address, memo: payload.memo)
    }

    private let solanaKit: SolanaKit.Kit
    private let account: Account
    private let kitManager: SolanaKitManager
    private let token: Token
    let baseToken: Token
    private let adapter: ISendSolanaAdapter & IBalanceAdapter
    private let amount: Decimal
    private let address: String
    private let memo: String?

    init(solanaKit: SolanaKit.Kit, account: Account, kitManager: SolanaKitManager, token: Token, baseToken: Token, adapter: ISendSolanaAdapter & IBalanceAdapter, amount: Decimal, address: String, memo: String?) {
        self.solanaKit = solanaKit
        self.account = account
        self.kitManager = kitManager
        self.token = token
        self.baseToken = baseToken
        self.adapter = adapter
        self.amount = amount
        self.address = address
        self.memo = memo
    }
}

extension SolanaSendHandler: ISendHandler {
    var expirationDuration: Int? {
        10
    }

    func sendData(transactionSettings _: TransactionSettings?) async throws -> ISendData {
        let fee = adapter.fee
        var transactionError: Error?
        var finalAmount = amount

        let solBalance = solanaKit.balance

        if token.type.isNative {
            if amount == solBalance {
                // Send max: subtract fee
                finalAmount = max(0, solBalance - fee)
                if finalAmount == 0 {
                    transactionError = TransactionError.insufficientSolBalance(balance: solBalance)
                }
            } else if amount + fee > solBalance {
                transactionError = TransactionError.insufficientSolBalance(balance: solBalance)
            }
        } else {
            // SPL token: need SOL balance to cover fee
            if solBalance < fee {
                transactionError = TransactionError.insufficientSolBalance(balance: solBalance)
            }
        }

        return SendData(
            token: token,
            amount: finalAmount,
            address: address,
            memo: memo,
            fee: fee,
            transactionError: transactionError
        )
    }

    func send(data: ISendData) async throws {
        _ = try await sendCapturingRef(data: data)
    }
}

extension SolanaSendHandler: ISendHandlerRefCapturing {
    /// Same broadcast path as `send`, returning the on-chain tx hash.
    func sendCapturingRef(data: ISendData) async throws -> String {
        guard let data = data as? SendData else {
            throw SendError.invalidData
        }

        // the key is not read here: the adapter signs when the kit asks
        let signer = try kitManager.signer(account: account)
        let fullTransaction: FullTransaction

        if token.type.isNative {
            fullTransaction = try await adapter.sendSol(toAddress: data.address, amount: data.amount, signer: signer)
        } else {
            guard case let .spl(mintAddress) = token.type else {
                throw SendError.invalidData
            }
            fullTransaction = try await adapter.sendSpl(
                mintAddress: mintAddress,
                toAddress: data.address,
                amount: data.amount,
                decimals: token.decimals,
                signer: signer
            )
        }

        return fullTransaction.transaction.hash
    }
}

extension SolanaSendHandler {
    class SendData: ISendData {
        let token: Token
        let amount: Decimal
        let address: String
        let memo: String?
        private let fee: Decimal
        private let transactionError: Error?

        init(token: Token, amount: Decimal, address: String, memo: String?, fee: Decimal, transactionError: Error?) {
            self.token = token
            self.amount = amount
            self.address = address
            self.memo = memo
            self.fee = fee
            self.transactionError = transactionError
        }

        var feeData: FeeData? {
            nil
        }

        var canSend: Bool {
            transactionError == nil
        }

        var customSendButtonTitle: String? {
            nil
        }

        var rateCoins: [Coin] {
            [token.coin]
        }

        private func caution(transactionError: Error, feeToken: Token) -> CautionNew {
            let kind: CautionKind

            if let solanaError = transactionError as? SolanaSendHandler.TransactionError {
                let appValue: AppValue

                switch solanaError {
                case let .insufficientSolBalance(balance):
                    appValue = AppValue(token: feeToken, value: balance)
                case let .insufficientTokenBalance(balance, token):
                    // The sent token, not feeToken: an SPL shortfall formatted with SOL decimals would
                    // show a wrong figure, not merely a wrong symbol.
                    appValue = AppValue(token: token, value: balance)
                }

                kind = .insufficientFeeBalance(appValue.formattedShort() ?? "")
            } else {
                kind = .error(transactionError.convertedError.smartDescription)
            }

            return CautionNew(kind)
        }

        func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
            var cautions = [CautionNew]()

            if let transactionError {
                cautions.append(caution(transactionError: transactionError, feeToken: baseToken))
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
                    blockchainType: .solana,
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
            let appValue = AppValue(token: baseToken, value: fee)
            let currencyValue = rates[baseToken.coin.uid].map { CurrencyValue(currency: currency, value: fee * $0) }

            return [
                .fee(
                    title: .networkFee,
                    amountData: .init(appValue: appValue, currencyValue: currencyValue),
                    identifier: TestTags.confirmNetworkFee
                ),
            ]
        }

        func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
            let flow = flowSection(baseToken: baseToken, currency: currency, rates: rates)
            let fields = fields(baseToken: baseToken, currency: currency, rates: rates)
            let feeFields = feeFields(baseToken: baseToken, currency: currency, rates: rates)

            return [flow, .init(fields + feeFields, isMain: false)].compactMap { $0 }
        }
    }
}

extension SolanaSendHandler {
    enum SendError: Error {
        case invalidData
    }

    enum TransactionError: Error {
        case insufficientSolBalance(balance: Decimal)
        case insufficientTokenBalance(balance: Decimal, token: Token)
    }
}

extension SolanaSendHandler {
    static func instance(token: Token, amount: Decimal, address: String, memo: String?) -> SolanaSendHandler? {
        guard let baseToken = try? SolanaPlugin.shared.coinManager.token(query: .init(blockchainType: .solana, tokenType: .native)), let adapter = SolanaPlugin.shared.adapterManager.adapter(for: token) as? ISendSolanaAdapter & IBalanceAdapter, let solanaKit = SolanaPlugin.shared.kitManager.solanaKit,
              let account = SolanaPlugin.shared.accountManager.activeAccount,
              SolanaKeyRefs.key(accountType: account.type) != nil
        else {
            return nil
        }

        return SolanaSendHandler(
            solanaKit: solanaKit,
            account: account,
            kitManager: SolanaPlugin.shared.kitManager,
            token: token,
            baseToken: baseToken,
            adapter: adapter,
            amount: amount,
            address: address,
            memo: memo
        )
    }
}
