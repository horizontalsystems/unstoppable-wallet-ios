import Foundation
import MarketKit
import WalletCore

class MigrationSendHandler: SendHandler {
    override class func instance(sendData: WalletCore.SendData) -> ISendHandler? {
        guard sendData.isZcashMigration else { return nil }
        return instance()
    }

    private let token: Token
    private let adapter: ZcashAdapter

    init(token: Token, adapter: ZcashAdapter) {
        self.token = token
        self.adapter = adapter
    }
}

extension MigrationSendHandler: ISendHandler {
    var baseToken: Token {
        token
    }

    func sendData(transactionSettings _: TransactionSettings?) async throws -> ISendData {
        let proposal = try await adapter.migrationProposal()
        return SendData(token: token, amount: proposal.amount, fee: proposal.fee)
    }

    func send(data _: ISendData) async throws {
        _ = try await adapter.performMigration()
    }
}

extension MigrationSendHandler {
    class SendData: ISendData {
        private let token: Token
        let amount: Decimal
        let fee: Decimal
        var transactionError: Error?

        init(token: Token, amount: Decimal, fee: Decimal) {
            self.token = token
            self.amount = amount
            self.fee = fee
        }

        var feeData: FeeData? {
            .zcash(fee: fee)
        }

        var canSend: Bool {
            transactionError == nil
        }

        var rateCoins: [Coin] {
            [token.coin]
        }

        func cautions(baseToken _: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
            [CautionNew(
                title: String(localized: "zcash.migration.warning.title", bundle: .module),
                text: String(localized: "zcash.migration.warning", bundle: .module),
                type: .warning
            )]
        }

        func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
            let flowFields: [SendField] = [
                .amount(
                    token: token,
                    appValueType: .regular(appValue: AppValue(token: token, value: amount)),
                    currencyValue: rates[token.coin.uid].map { CurrencyValue(currency: currency, value: $0 * amount) },
                    identifier: TestTags.confirmAmount
                ),
            ]

            let appValue = AppValue(token: baseToken, value: fee)
            let currencyValue = rates[baseToken.coin.uid].map { CurrencyValue(currency: currency, value: fee * $0) }

            return [
                .init(flowFields, isFlow: true),
                .init([
                    .fee(
                        title: ComponentInformedTitle("fee_settings.network_fee".localized, info: .fee),
                        amountData: .init(appValue: appValue, currencyValue: currencyValue),
                        identifier: TestTags.confirmNetworkFee
                    ),
                ], isMain: false),
            ]
        }
    }
}

extension MigrationSendHandler {
    static func instance() -> MigrationSendHandler? {
        let plugin = ZcashPlugin.shared
        guard let token = try? plugin.coinManager.token(query: .init(blockchainType: .zcash, tokenType: .native)), let adapter = plugin.adapterManager.adapter(for: token) as? ZcashAdapter else {
            return nil
        }

        return MigrationSendHandler(token: token, adapter: adapter)
    }
}
