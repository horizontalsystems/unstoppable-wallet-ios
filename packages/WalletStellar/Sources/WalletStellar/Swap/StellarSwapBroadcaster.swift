import Foundation
import MarketKit
import WalletCore

class StellarSwapBroadcaster: ISwapBroadcaster {
    private let account: Account
    private let kitManager: StellarKitManager

    init(account: Account, kitManager: StellarKitManager) {
        self.account = account
        self.kitManager = kitManager
    }

    func prepare(_ executable: ISwapExecutable) async throws -> IPrepared {
        DirectPrepared(executable: executable)
    }

    func submit(_ prepared: IPrepared) async throws -> BroadcastResult {
        guard let prepared = prepared as? DirectPrepared, let executable = prepared.executable as? StellarExecutable else {
            throw SwapBroadcasterError.dataMismatch
        }

        let keyPair = try StellarKitManager.keyPair(accountType: account.type)

        let txHash = try await StellarSendHelper.send(
            transactionData: executable.transactionData,
            token: executable.token,
            adjustNativeBalance: false,
            keyPair: keyPair,
            stellarKit: kitManager.stellarKit
        )

        return BroadcastResult(txHash: txHash, trackingHandle: nil)
    }
}

extension StellarSwapBroadcaster: ISwapBroadcasterType {
    static func make(blockchainType: BlockchainType, account: Account) -> ISwapBroadcaster? {
        guard blockchainType == .stellar else {
            return nil
        }

        return StellarSwapBroadcaster(account: account, kitManager: StellarPlugin.shared.kitManager)
    }
}
