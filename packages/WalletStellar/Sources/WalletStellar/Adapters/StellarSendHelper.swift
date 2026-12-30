import Foundation
import MarketKit
import StellarKit
import stellarsdk
import WalletCore

class StellarSendHelper {
    /// Two base reserves; fixed, as Android's StellarAdapter.getMinimumSendAmount
    static let minimumFirstDeposit: Decimal = 1

    static func preparePayment(
        asset: StellarKit.Asset,
        amount: Decimal,
        adjustNativeBalance: Bool,
        accountId: String,
        stellarKit: StellarKit.Kit
    ) async throws -> PaymentResult {
        let baseFee = try await stellarKit.baseFee()
        let stellarBalance = stellarKit.account?.availableBalance ?? 0

        var adjustedAmount = amount

        // Adjust amount if sending all native balance
        if asset.isNative, adjustNativeBalance, amount == stellarBalance {
            adjustedAmount -= baseFee
        }

        // Calculate total native amount needed
        var totalNativeAmount: Decimal = baseFee
        if asset.isNative {
            totalNativeAmount += adjustedAmount
        }

        // Validate balance
        guard stellarBalance >= totalNativeAmount else {
            throw TransactionError.insufficientStellarBalance(balance: stellarBalance)
        }

        // Build operation
        let destinationAccount = try await StellarKit.Kit.account(accountId: accountId)
        let operation: stellarsdk.Operation

        if let destinationAccount {
            guard destinationAccount.assetBalanceMap[asset] != nil else {
                throw TransactionError.noTrustline
            }

            operation = try stellarKit.paymentOperation(
                asset: asset,
                destinationAccountId: accountId,
                amount: adjustedAmount
            )
        } else {
            if asset.isNative {
                // The network creates an account only from the base reserve upwards; the amount
                // that is actually sent (net of the fee on a send-all) is what counts, as on Android
                guard adjustedAmount >= minimumFirstDeposit else {
                    throw TransactionError.belowMinimumFirstDeposit(minimum: minimumFirstDeposit)
                }

                operation = try stellarKit.createAccountOperation(
                    destinationAccountId: accountId,
                    amount: adjustedAmount
                )
            } else {
                throw TransactionError.noTrustline
            }
        }

        return PaymentResult(
            operations: [operation],
            fee: baseFee,
            adjustedAmount: adjustedAmount
        )
    }

    static func send(
        operations: [stellarsdk.Operation],
        memo: Memo,
        signer: any StellarKit.ISigner
    ) async throws -> String {
        try await StellarKit.Kit.send(
            operations: operations,
            memo: memo,
            signer: signer
        )
    }

    /// Returns the submitted transaction's hash — swap flows report it to uswap-server's
    /// `/v3/track` as `inboundTxHash` (verified on Horizon by the server). A payment needs the account's
    /// `stellarKit`; a server-built envelope does not.
    @discardableResult static func send(
        transactionData: TransactionData,
        token _: Token,
        adjustNativeBalance: Bool,
        signer: any StellarKit.ISigner,
        stellarKit: StellarKit.Kit?
    ) async throws -> String {
        switch transactionData {
        case let .envelope(envelope):
            return try await StellarKit.Kit.send(
                transactionEnvelope: envelope,
                signer: signer
            )

        case let .payment(asset, amount, accountId, memo):
            guard let stellarKit else {
                throw SendError.noStellarKit
            }

            let result = try await preparePayment(
                asset: asset,
                amount: amount,
                adjustNativeBalance: adjustNativeBalance,
                accountId: accountId,
                stellarKit: stellarKit
            )

            let memoObject = memo.map { Memo.text($0) } ?? Memo.none

            return try await send(
                operations: result.operations,
                memo: memoObject,
                signer: signer
            )
        }
    }
}

// UI Part

extension StellarSendHelper {
    static func caution(transactionError: Error, feeToken: Token) -> CautionNew {
        let kind: CautionKind

        if let stellarError = transactionError as? TransactionError {
            switch stellarError {
            case let .insufficientStellarBalance(balance):
                let appValue = AppValue(token: feeToken, value: balance)
                let balanceString = appValue.formattedShort()

                kind = .insufficientFeeBalance(balanceString ?? "")
            case .noTrustline:
                kind = .custom(
                    title: String(localized: "send.stellar.no_trustline.title", bundle: .module),
                    text: String(localized: "send.stellar.no_trustline.description", bundle: .module),
                    type: .error
                )
            case let .belowMinimumFirstDeposit(minimum):
                let minimumString = AppValue(token: feeToken, value: minimum).formattedFull()

                kind = .minimumAmount(minimumString ?? "")
            }
        } else {
            kind = .error(transactionError.convertedError.smartDescription)
        }

        return CautionNew(kind)
    }

    static func feeFields(
        fee: Decimal?,
        feeToken: Token,
        currency: Currency,
        feeTokenRate: Decimal?,
        identifier: String? = nil
    ) -> [SendField] {
        var viewItems = [SendField]()

        if let fee {
            let appValue = AppValue(token: feeToken, value: fee)
            let currencyValue = feeTokenRate.map { CurrencyValue(currency: currency, value: fee * $0) }

            viewItems.append(
                .fee(
                    title: .networkFee,
                    amountData: .init(appValue: appValue, currencyValue: currencyValue),
                    identifier: identifier
                )
            )
        }

        return viewItems
    }
}

extension StellarSendHelper {
    enum TransactionData {
        case envelope(String)
        case payment(asset: StellarKit.Asset, amount: Decimal, accountId: String, memo: String?)
    }

    struct PaymentResult {
        let operations: [stellarsdk.Operation]
        let fee: Decimal
        let adjustedAmount: Decimal
    }

    enum SendError: Error {
        case noStellarKit
    }

    enum TransactionError: Error {
        case insufficientStellarBalance(balance: Decimal)
        case noTrustline
        case belowMinimumFirstDeposit(minimum: Decimal)
    }
}
