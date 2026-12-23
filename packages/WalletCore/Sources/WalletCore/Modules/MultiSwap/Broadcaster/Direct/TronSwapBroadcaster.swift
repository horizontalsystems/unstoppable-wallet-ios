import Alamofire
import Foundation
import HsToolKit
import MarketKit
import TronKit

class TronSwapBroadcaster: ISwapBroadcaster {
    private let tronKitWrapper: TronKitWrapper
    private let reachabilityManager: ReachabilityManager

    init(tronKitWrapper: TronKitWrapper, reachabilityManager: ReachabilityManager) {
        self.tronKitWrapper = tronKitWrapper
        self.reachabilityManager = reachabilityManager
    }

    func prepare(_ executable: ISwapExecutable) async throws -> IPrepared {
        DirectPrepared(executable: executable)
    }

    func submit(_ prepared: IPrepared) async throws -> BroadcastResult {
        guard let prepared = prepared as? DirectPrepared, let executable = prepared.executable as? TronExecutable else {
            throw SwapBroadcasterError.dataMismatch
        }
        guard let kind = executable.kind else {
            throw MultiSwapSendHandler.SendError.invalidTransactionData
        }

        let created: CreatedTransactionResponse

        switch kind {
        case let .created(serverCreated):
            try await tronKitWrapper.send(createdTranaction: serverCreated)
            created = serverCreated
        case let .transfer(transfer):
            // Refused before the kit is called, so a vault deposit is surely unsent
            if transfer.memo != nil, !reachabilityManager.isReachable {
                throw AppError.noConnection
            }

            do {
                created = try await tronKitWrapper.send(contract: transfer.contract, feeLimit: transfer.feeLimit, memo: transfer.memo)
            } catch {
                // A memo marks a vault deposit: a second one after a lost reply would be a second swap
                guard transfer.memo != nil else {
                    throw error
                }

                let depositError = Self.vaultDepositError(error)

                if depositError.isMaybeSent {
                    Core.instance?.logError(message: "tron vault deposit maybe sent: \(Self.logDescription(error))", save: false)
                }

                throw depositError
            }
        }

        // The Tron tx hash IS the created transaction's `txID` (sha256 of raw_data — the value we
        // sign, which becomes the on-chain hash; with a memo, the kit returns the hash of the bytes that
        // carry it, not the node's). Surface it as the broadcast hash so USwap swaps
        // (e.g. LI.FI Tron-source) can track by `inboundTxHash`; without it the track call would
        // omit the hash and the server can't poll the provider's status.
        return BroadcastResult(txHash: created.txID.hs.hex, trackingHandle: nil)
    }
}

extension TronSwapBroadcaster {
    /// Whether the error is thrown only before the broadcast. Any other error is treated as possibly sent: the kit
    /// throws the same types while creating the transaction and while broadcasting it.
    private static func isProvablyUnsent(_ error: Error) -> Bool {
        error is TronKit.Kit.SendError || error is TronKit.Kit.SendVerificationError || error is TronKitWrapper.SignerError
    }

    static func vaultDepositError(_ error: Error) -> Error {
        isProvablyUnsent(error) ? error : TronTransactionMaybeSentError(underlying: error)
    }

    /// Types and codes only: the text of a transport error holds the node's URL, which may carry the user's API key,
    /// and the text of a reply error holds the node's reply.
    private static func logDescription(_ error: Error) -> String {
        let cause = (error as? AFError)?.underlyingError ?? error
        let nsError = cause as NSError
        let statusCode = (cause as? NetworkManager.ResponseError)?.statusCode.map { ", status \($0)" } ?? ""

        return "\(type(of: cause)), \(nsError.domain) \(nsError.code)\(statusCode)"
    }
}

/// The send of a vault deposit failed at a point where the transaction may already be on the network.
struct TronTransactionMaybeSentError: MaybeSentError, UserFacingError {
    let underlying: Error

    var errorDescription: String? {
        "swap.confirmation.deposit_maybe_sent".localized
    }
}

extension TronSwapBroadcaster: ISwapBroadcasterType {
    static func make(blockchainType: BlockchainType, account _: Account) -> ISwapBroadcaster? {
        guard blockchainType == .tron,
              let tronKitWrapper = Core.shared.tronAccountManager.tronKitManager.tronKitWrapper,
              tronKitWrapper.signer != nil
        else {
            return nil
        }

        return TronSwapBroadcaster(tronKitWrapper: tronKitWrapper, reachabilityManager: Core.shared.reachabilityManager)
    }
}
