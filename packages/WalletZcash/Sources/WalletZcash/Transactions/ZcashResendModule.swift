import Foundation
import WalletCore
import ZODLSwiftWalletSDK

enum ZcashResendModule {
    /// Throws before anything is sent when the record cannot be resent; otherwise asks the host's `ZcashUI` for the send
    /// screen, which calls `onSent` after the send succeeds.
    static func request(adapter: ITransactionsAdapter, transactionRecord: ZcashOutgoingTransactionRecord, onSent: @escaping () -> Void) throws {
        let sendData = try sendData(adapter: adapter, transactionRecord: transactionRecord)
        let address = try address(transactionRecord: transactionRecord)

        ZcashPlugin.shared.request(.resendRequested(sendData: sendData, address: address, onSent: onSent))
    }

    private static func sendData(adapter: ITransactionsAdapter, transactionRecord: ZcashOutgoingTransactionRecord) throws -> SendData {
        guard let zcashAdapter = adapter as? ZcashAdapter else {
            throw AppError.unknownError
        }

        let address = try address(transactionRecord: transactionRecord)
        guard let recipient = zcashAdapter.recipient(from: address) else {
            throw AppError.addressInvalid
        }

        let marginalFee = Zatoshi(ZcashAdapter.defaultZip317MarginalFee.amount * 4)
        return .zcashResend(
            amount: abs(transactionRecord.value.value),
            recipient: recipient,
            memo: transactionRecord.memo,
            initialTransactionSettings: .zcash(
                zip317MarginalFee: marginalFee
            )
        )
    }

    private static func address(transactionRecord: ZcashOutgoingTransactionRecord) throws -> String {
        guard let address = transactionRecord.to else {
            throw AppError.addressInvalid
        }

        return address
    }
}
