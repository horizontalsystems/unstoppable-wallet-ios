import Foundation
import MarketKit
import WalletCore

class ZcashSwapBroadcaster: ISwapBroadcaster {
    private let adapterManager: AdapterManager

    init(adapterManager: AdapterManager) {
        self.adapterManager = adapterManager
    }

    func prepare(_ executable: ISwapExecutable) async throws -> IPrepared {
        DirectPrepared(executable: executable)
    }

    func submit(_ prepared: IPrepared) async throws -> BroadcastResult {
        guard let prepared = prepared as? DirectPrepared, let executable = prepared.executable as? ZcashExecutable else {
            throw SwapBroadcasterError.dataMismatch
        }
        guard let adapter = adapterManager.adapter(for: executable.token) as? ZcashAdapter else {
            throw ZcashSwapError.noZcashAdapter
        }
        guard let proposal = executable.proposal else {
            throw ZcashSwapError.noProposal
        }

        // the swap's confirmation showed the public-funds warning for exactly these proposals
        let hash = try await adapter.send(proposal: proposal, allowsQuantumSafe: proposal.spendsTransparentFunds)
        // the next sell names a new unified address
        ZcashSwapAddresses.forgetUnifiedAddresses()

        return BroadcastResult(txHash: hash, trackingHandle: nil)
    }
}

extension ZcashSwapBroadcaster: ISwapBroadcasterType {
    static func make(blockchainType: BlockchainType, account _: Account) -> ISwapBroadcaster? {
        guard blockchainType == .zcash else {
            return nil
        }

        return ZcashSwapBroadcaster(adapterManager: ZcashPlugin.shared.adapterManager)
    }
}
