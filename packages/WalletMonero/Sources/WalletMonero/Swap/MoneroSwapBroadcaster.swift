import Foundation
import MarketKit
import WalletCore

class MoneroSwapBroadcaster: ISwapBroadcaster {
    private let adapterManager: AdapterManager

    init(adapterManager: AdapterManager) {
        self.adapterManager = adapterManager
    }

    /// Builds and signs the deposit, now that the order exists and its deposit address is known, and checks that it
    /// pays the provider exactly the amount the order was created for. `submit` broadcasts this transaction as built.
    /// A deposit the wallet cannot build (the funds are short of the amount and its real fee) fails here, before
    /// anything is sent.
    func prepare(_ executable: ISwapExecutable) async throws -> IPrepared {
        guard let executable = executable as? MoneroExecutable else {
            throw SwapBroadcasterError.dataMismatch
        }
        guard let adapter = adapterManager.adapter(for: executable.token) as? MoneroAdapter else {
            throw MoneroSwapError.noMoneroAdapter
        }

        let requested = try MoneroSwapAmount.piconero(amount: executable.amount, coinRate: adapter.coinRate)
        let request = MoneroSendRequest(address: executable.address, amount: executable.amount, priority: executable.priority, memo: executable.memo, selectedKeyImages: nil)

        // The adapter is looked up again on every try: a node switch replaces it.
        return try await Self.prepare(request: request, requested: requested) { [adapterManager] in
            adapter.current(adapterManager: adapterManager)
        }
    }

    /// Broadcasts the transaction `prepare` built, on the adapter that built it. A failure after which the deposit may
    /// be on the network, which includes every failure the kit's contract does not name, is thrown as a
    /// `MaybeSentError`, and the swap is then kept as pending; the kit's other errors are thrown as they are, and
    /// sent nothing.
    func submit(_ prepared: IPrepared) async throws -> BroadcastResult {
        guard let prepared = prepared as? MoneroSwapPrepared else {
            throw SwapBroadcasterError.dataMismatch
        }

        try Self.commit(prepared.transaction, backend: prepared.backend)

        return BroadcastResult(txHash: nil, trackingHandle: nil)
    }

    /// Builds the deposit on the backend that is current when the wallet is open, and keeps it only when it pays
    /// `requested` piconero.
    static func prepare(
        request: MoneroSendRequest, requested: UInt64,
        timeout: TimeInterval = MoneroWalletOpenWait.timeout, interval: TimeInterval = MoneroWalletOpenWait.interval,
        backend: () -> MoneroPreparedSendBackend
    ) async throws -> MoneroSwapPrepared {
        let (transaction, current) = try await MoneroWalletOpenWait.run(timeout: timeout, interval: interval) {
            let current = backend()
            return try (current.prepare(request), current)
        }

        try verify(transaction, requested: requested, backend: current)

        return MoneroSwapPrepared(transaction: transaction, backend: current)
    }

    /// A built deposit that does not pay what the provider was told is freed, not sent.
    static func verify(_ transaction: MoneroPreparedTransaction, requested: UInt64, backend: MoneroPreparedSendBackend) throws {
        do {
            try MoneroSwapAmount.verify(prepared: transaction, requested: requested)
        } catch {
            backend.discard(transaction)
            throw error
        }
    }

    /// One broadcast, and one more of the same transaction when the node was not reached: nothing was sent then, and
    /// the order is created already. A transaction that certainly was not sent is freed; one that may have been is
    /// left to the kit, and its failure is thrown as a `MaybeSentError`.
    static func commit(_ transaction: MoneroPreparedTransaction, backend: MoneroPreparedSendBackend) throws {
        do {
            _ = try backend.commit(transaction)
        } catch {
            switch MoneroPreparedSendRules.failureAction(error) {
            case .retrySameTransaction:
                do {
                    _ = try backend.commit(transaction)
                } catch {
                    guard MoneroPreparedSendRules.failureAction(error) != .checkTransactions else {
                        throw MoneroPreparedSendRules.maybeSentError(error)
                    }
                    backend.discard(transaction)
                    throw error
                }
            case .prepareAgain:
                backend.discard(transaction)
                throw error
            case .checkTransactions:
                throw MoneroPreparedSendRules.maybeSentError(error)
            }
        }
    }
}

/// The deposit of a swap, built and not sent yet, and the adapter whose kit holds it.
struct MoneroSwapPrepared: IPrepared {
    let transaction: MoneroPreparedTransaction
    let backend: MoneroPreparedSendBackend
}

extension MoneroSwapBroadcaster: ISwapBroadcasterType {
    static func make(blockchainType: BlockchainType, account _: Account) -> ISwapBroadcaster? {
        guard blockchainType == .monero else {
            return nil
        }

        return MoneroSwapBroadcaster(adapterManager: MoneroPlugin.shared.adapterManager)
    }
}
