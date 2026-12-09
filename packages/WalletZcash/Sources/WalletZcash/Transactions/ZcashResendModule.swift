import Foundation
import WalletCore
import ZODLSwiftWalletSDK

enum ZcashResendModule {
    static func present(adapter: ITransactionsAdapter, transactionRecord: ZcashOutgoingTransactionRecord, onSuccess: @escaping () -> Void) throws {
        let sendData = try sendData(adapter: adapter, transactionRecord: transactionRecord)
        let address = try address(transactionRecord: transactionRecord)

        Coordinator.shared.present { isPresented in
            RegularSendViewWrapper(
                sendData: sendData,
                address: address,
                isPresented: isPresented,
                onSuccess: onSuccess
            )
        }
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
