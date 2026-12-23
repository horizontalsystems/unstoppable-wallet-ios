import Foundation
import RxSwift
import WalletCore
import ZODLSwiftWalletSDK

class ZcashTransactionPool {
    // internal lock: pool is mutated from serialized history operations and read from Rx threads
    private let stateQueue = DispatchQueue(label: "\(ZcashPlugin.shared.appLabel).zcash-transaction-pool", qos: .userInitiated)
    private var confirmedTransactions = Set<ZcashTransactionWrapper>()
    private var pendingTransactions = Set<ZcashTransactionWrapper>()

    private let accountId: AccountUUID
    private let synchronizer: Synchronizer
    /// Read once: an account's post-quantum address does not change.
    private var ownQuantumSafeAddress: String?

    init(accountId: AccountUUID, synchronizer: Synchronizer) {
        self.accountId = accountId
        self.synchronizer = synchronizer
    }

    private func transactions(filter: TransactionTypeFilter, address: String?) -> [ZcashTransactionWrapper] {
        let snapshot: (confirmed: Set<ZcashTransactionWrapper>, pending: Set<ZcashTransactionWrapper>) = stateQueue.sync {
            (confirmed: self.confirmedTransactions, pending: self.pendingTransactions)
        }
        var confirmedTransactions = snapshot.confirmed
        var pendingTransactions = snapshot.pending
        switch filter {
        case .all: ()
        case .incoming:
            confirmedTransactions = confirmedTransactions.filter { !$0.isSentTransaction }
            pendingTransactions = pendingTransactions.filter { !$0.isSentTransaction }
        case .outgoing:
            confirmedTransactions = confirmedTransactions.filter(\.isSentTransaction)
            pendingTransactions = pendingTransactions.filter { !$0.isSentTransaction }
        default:
            confirmedTransactions = []
            pendingTransactions = []
        }

        var allTransactions = confirmedTransactions.union(pendingTransactions)
        if let address {
            allTransactions = allTransactions.filter { tx in
                tx.recipientAddress?.lowercased() == address.lowercased()
            }
        }

        return Array(allTransactions).sorted()
    }

    private func zcashTransactions(_ transactions: [ZcashTransaction.Overview], lastBlockHeight: Int) async -> [ZcashTransactionWrapper] {
        // One batched read for all transactions instead of two per transaction: the SDK's getMemos
        // and getRecipients are both just a read of the same outputs (MOB-1953)
        let outputsByRawID = await synchronizer.getTransactionOutputs(for: transactions)
        let scannedHeight = synchronizer.latestState.fullyScannedHeight
        if ownQuantumSafeAddress == nil {
            ownQuantumSafeAddress = await ZcashQuantumSafe.ownAddress(synchronizer: synchronizer, accountId: accountId)
        }
        let ownQuantumSafeAddress = ownQuantumSafeAddress

        var wrapped = [ZcashTransactionWrapper]()
        for tx in transactions {
            let outputs = outputsByRawID[tx.rawID] ?? []
            let firstMemo = outputs
                .compactMap(\.memo)
                .compactMap { $0.toString() }
                .first
            let recipients = ZcashQuantumSafe.paidRecipients(
                outputs.map(\.recipient), ownAddress: ownQuantumSafeAddress, isSent: tx.isSentTransaction
            )

            let selfTransfer = ZcashQuantumSafe.selfTransferValue(
                outputs.map { (recipient: $0.recipient, value: $0.value) }, ownAddress: ownQuantumSafeAddress, isSent: tx.isSentTransaction
            )

            let sender = tx.isSentTransaction ? nil : tx.raw.flatMap {
                ZcashTransactionSenders.sender(raw: $0, networkType: ZcashAdapter.networkType)
            }

            // change of a payment that spent post-quantum coins returns to the own post-quantum address with
            // the address on it: it is not a payment to an own address
            let addressed = outputs.filter { $0.recipient.hasAddress && $0.recipient.address != ownQuantumSafeAddress }.map { output in
                (value: output.value, isTransparent: {
                    if case .transaparent = output.pool {
                        true
                    } else {
                        false
                    }
                }())
            }

            // what the account received and did not send itself
            let receivedAt = tx.isSentTransaction ? nil : ZcashReceiveAddressType.received(
                outputs.filter { $0.fromAccount == nil }.map { output in
                    (
                        isTransparent: {
                            if case .transaparent = output.pool {
                                true
                            } else {
                                false
                            }
                        }(),
                        isPostQuantum: output.recipient.address.map { ZcashQuantumSafe.isPostQuantumTransparent(address: $0) } ?? false
                    )
                }
            )

            if let tx = ZcashTransactionWrapper(
                accountId: accountId, tx: tx, memo: firstMemo, recipients: recipients, quantumSafeSelfTransfer: selfTransfer,
                senderAddress: sender, receivedAt: receivedAt, addressedOutputs: addressed, lastBlockHeight: lastBlockHeight, scannedHeight: scannedHeight
            ) {
                wrapped.append(tx)
            }
        }
        return wrapped
    }

    private func sync(own: inout Set<ZcashTransactionWrapper>, incoming: [ZcashTransactionWrapper]) {
        incoming.forEach { transaction in own.update(with: transaction) }
    }

    func initTransactions() async {
        let overviews = await synchronizer.transactions
//        let pending = await synchronizer.pendingTransactions

//        pendingTransactions = await Set(zcashTransactions(pending, lastBlockHeight: 0))
        let confirmed = await Set(zcashTransactions(overviews, lastBlockHeight: 0))
        stateQueue.sync { confirmedTransactions = confirmed }
    }

    func sync(transactions: [ZcashTransaction.Overview], lastBlockHeight: Int) async -> [ZcashTransactionWrapper] {
        let txs = await zcashTransactions(transactions, lastBlockHeight: lastBlockHeight)
        // TODO: sync pending and confirmed but How?
        stateQueue.sync { sync(own: &confirmedTransactions, incoming: txs) }
        return txs
    }

    func transaction(by hash: String) -> ZcashTransactionWrapper? {
        transactions(filter: .all, address: nil).first { $0.transactionHash == hash }
    }

    func contains(hash: String) -> Bool {
        stateQueue.sync {
            confirmedTransactions.contains { $0.transactionHash == hash } || pendingTransactions.contains { $0.transactionHash == hash }
        }
    }

    /// The newest by mined height, unmined ones newest of all; expired unmined and failed ones do not count. Not
    /// by timestamp: an unmined wrapper's timestamp is the wrap time, renewed on every resync.
    private func latest(lastBlockHeight: Int, where isIncluded: (ZcashTransactionWrapper) -> Bool) -> ZcashTransactionWrapper? {
        let snapshot = stateQueue.sync { confirmedTransactions.union(pendingTransactions) }

        return snapshot
            .filter { transaction in
                guard isIncluded(transaction), !transaction.failed else {
                    return false
                }
                if transaction.minedHeight == nil, let expiryHeight = transaction.expiryHeight, expiryHeight > 0, expiryHeight <= lastBlockHeight {
                    return false
                }
                return true
            }
            .max { lhs, rhs in
                (lhs.minedHeight ?? Int.max, lhs.expiryHeight ?? 0, lhs.timestamp) < (rhs.minedHeight ?? Int.max, rhs.expiryHeight ?? 0, rhs.timestamp)
            }
    }

    /// The wallet's newest own transaction: a send, a shielding or an internal transfer; incoming ones do not count.
    func latestOwnTransaction(lastBlockHeight: Int) -> ZcashTransactionWrapper? {
        latest(lastBlockHeight: lastBlockHeight) { $0.isSentTransaction || $0.shieldDirection != nil }
    }

    func latestShielding(lastBlockHeight: Int) -> ZcashTransactionWrapper? {
        latest(lastBlockHeight: lastBlockHeight) { $0.shieldDirection == .shield }
    }
}

extension ZcashTransactionPool {
    var all: [ZcashTransactionWrapper] {
        transactions(filter: .all, address: nil)
    }

    func transactionsSingle(paginationData: String?, filter: TransactionTypeFilter, descending: Bool, address: String? = nil, limit: Int?) -> RxSwift.Single<[ZcashTransactionWrapper]> {
        let transactions = transactions(filter: filter, address: address).sorted(by: descending ? (<) : (>))

        var limited: [ZcashTransactionWrapper]
        if let data = paginationData, let index = transactions.firstIndex(where: { $0.transactionHash == data }) {
            limited = Array(transactions.suffix(from: index + 1))
        } else {
            limited = transactions
        }

        if let limit {
            limited = Array(limited.prefix(limit))
        }

        return .just(limited)
    }
}

extension TransactionRecipient {
    var hasAddress: Bool {
        switch self {
        case .address: return true
        case .internalAccount: return false
        }
    }

    var address: String? {
        switch self {
        case let .address(recipient): return recipient.stringEncoded
        default: return nil
        }
    }
}
