import Foundation
import MarketKit
import WalletCore

class XrpSwapBroadcaster: ISwapBroadcaster {
    private let account: Account
    private let adapterManager: AdapterManager
    private let kitManager: XrpKitManager

    init(account: Account, adapterManager: AdapterManager, kitManager: XrpKitManager) {
        self.account = account
        self.adapterManager = adapterManager
        self.kitManager = kitManager
    }

    func prepare(_ executable: ISwapExecutable) async throws -> IPrepared {
        DirectPrepared(executable: executable)
    }

    func submit(_ prepared: IPrepared) async throws -> BroadcastResult {
        guard let prepared = prepared as? DirectPrepared, let executable = prepared.executable as? XrpExecutable else {
            throw SwapBroadcasterError.dataMismatch
        }
        guard let adapter = adapterManager.adapter(for: executable.token) as? ISendXrpAdapter else {
            throw XrpSwapError.noXrpAdapter
        }

        let signer = try kitManager.signer(account: account)

        let hash = try await adapter.send(
            amount: executable.amount,
            address: executable.address,
            destinationTag: executable.destinationTag,
            signer: signer
        )

        return BroadcastResult(txHash: hash, trackingHandle: nil)
    }
}

extension XrpSwapBroadcaster: ISwapBroadcasterType {
    static func make(blockchainType: BlockchainType, account: Account) -> ISwapBroadcaster? {
        guard blockchainType == .xrp else {
            return nil
        }

        return XrpSwapBroadcaster(account: account, adapterManager: XrpPlugin.shared.adapterManager, kitManager: XrpPlugin.shared.kitManager)
    }
}
