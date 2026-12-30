import Foundation
import MarketKit
import TonKit
import WalletCore

class TonSwapBroadcaster: ISwapBroadcaster {
    private let account: WalletCore.Account
    private let adapterManager: AdapterManager
    private let kitManager: TonKitManager

    init(account: WalletCore.Account, adapterManager: AdapterManager, kitManager: TonKitManager) {
        self.account = account
        self.adapterManager = adapterManager
        self.kitManager = kitManager
    }

    func prepare(_ executable: ISwapExecutable) async throws -> IPrepared {
        DirectPrepared(executable: executable)
    }

    func submit(_ prepared: IPrepared) async throws -> BroadcastResult {
        guard let prepared = prepared as? DirectPrepared, let executable = prepared.executable as? TonExecutable else {
            throw SwapBroadcasterError.dataMismatch
        }
        guard let kind = executable.kind else {
            throw TonSwapError.invalidTransactionData
        }

        let signer = try kitManager.signer(account: account)
        let contract = TonKitManager.contract(publicKey: signer.publicKey)

        let transferData: TransferData

        switch kind {
        case let .param(param):
            transferData = try TonSendHelper.transferData(param: param, contract: contract)
        case let .transfer(transfer):
            guard let adapter = adapterManager.adapter(for: executable.token) as? ISendTonAdapter else {
                throw TonSwapError.noTonAdapter
            }

            transferData = try adapter.transferData(
                recipient: transfer.recipient,
                amount: .amount(value: transfer.amount),
                comment: transfer.comment
            )
        }

        // the TEP-467 normalized hash is derived before the send, so nothing throws after broadcast
        let txHash = try await TonSendHelper.sendReturningHash(
            transferData: transferData,
            contract: contract,
            signer: signer
        )

        return BroadcastResult(txHash: txHash, trackingHandle: nil)
    }
}

extension TonSwapBroadcaster: ISwapBroadcasterType {
    static func make(blockchainType: BlockchainType, account: WalletCore.Account) -> ISwapBroadcaster? {
        guard blockchainType == .ton else {
            return nil
        }

        return TonSwapBroadcaster(account: account, adapterManager: TonPlugin.shared.adapterManager, kitManager: TonPlugin.shared.kitManager)
    }
}
