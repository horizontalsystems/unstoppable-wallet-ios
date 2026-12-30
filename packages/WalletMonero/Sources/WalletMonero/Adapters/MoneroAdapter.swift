import Combine
import Foundation
import HsToolKit
import MarketKit
import MoneroKit
import RxSwift
import WalletCore

class MoneroAdapter {
    static let networkType: MoneroKit.NetworkType = .mainnet
    static let confirmationsThreshold = Int(Kit.confirmationsThreshold)

    var coinRate: Decimal {
        1_000_000_000_000
    } // pow(10, 12)

    private let kit: MoneroKit.Kit
    private let moneroBalanceDataSubject = PublishSubject<MoneroBalanceData>()
    private let lastBlockUpdatedSubject = PublishSubject<Void>()
    private let balanceStateSubject = PublishSubject<AdapterState>()
    let transactionRecordsSubject = PublishSubject<[MoneroTransactionRecord]>()
    private let depositAddressSubject = PassthroughSubject<DataStatus<DepositAddress>, Never>()

    // Written from the kit's event queue only, once init has set them, read from any thread.
    private let stateLock = NSLock()
    private var _balanceState: AdapterState
    private var _syncing = true

    var balanceState: AdapterState {
        stateLock.withLock { _balanceState }
    }

    var syncing: Bool {
        stateLock.withLock { _syncing }
    }

    /// Serialises `setActiveAccount`: a user's pick and the fallback of `accountsUpdated` run on different queues.
    private let accountLock = NSLock()

    let token: Token
    let birthdayHeight: Int
    private let transactionSource: TransactionSource
    private let accountId: String
    /// Tells this adapter from the one that replaces it for the same wallet: a prepared transaction belongs to one.
    private let instanceId = UUID()
    private let activeAccountStorage: MoneroActiveAccountStorage
    private let accountsSubject = PassthroughSubject<[MoneroKit.AccountInfo], Never>()

    // Guarded by walletOpenLock. `stopped` is set by stop(): the kit keeps its last sync state after it stops, so a
    // replaced adapter would otherwise look like one whose wallet is about to open. The lock is also held while
    // stop() and a recovery hand their calls to the kit, which only queues them: a recovery decided before a stop
    // can then never reach the kit after it and start a replaced adapter again.
    private let walletOpenLock = NSLock()
    private var stopped = false
    private var lastRecoveryAt: Date?
    private var notOpenSince: Date?
    private var lastNotOpenAt: Date?

    /// Two calls that found no wallet belong to one stretch when no more than this passed between them: the send
    /// screen asks for the fee once a minute.
    private static let notOpenStreakGap: TimeInterval = 90

    init(
        wallet: Wallet, restoreSettings: RestoreSettings, node: Node, activeAccountStorage: MoneroActiveAccountStorage, logger: Logger,
        reachabilityManager: ReachabilityManager
    ) throws {
        let logger = logger.scoped(with: "MoneroKit")
        let activeAccount = UInt32(exactly: activeAccountStorage.activeAccount(accountId: wallet.account.id)) ?? 0
        birthdayHeight = max(0, restoreSettings.birthdayHeight ?? 0)

        switch wallet.account.type {
        case let .mnemonic(words, passphrase, _):
            kit = try MoneroKit.Kit(
                wallet: .bip39(seed: words, passphrase: passphrase),
                account: activeAccount,
                restoreHeight: UInt64(birthdayHeight),
                walletId: wallet.account.id,
                node: node,
                networkType: Self.networkType,
                reachabilityManager: reachabilityManager,
                logger: logger
            )

        case let .moneroWatchAccount(address, viewKey):
            kit = try MoneroKit.Kit(
                wallet: .watch(address: address, viewKey: viewKey),
                account: activeAccount,
                restoreHeight: UInt64(birthdayHeight),
                walletId: wallet.account.id,
                node: node,
                networkType: Self.networkType,
                reachabilityManager: reachabilityManager,
                logger: logger
            )

        case let .moneroMnemonic(words, passphrase):
            kit = try MoneroKit.Kit(
                wallet: .legacy(seed: words, passphrase: passphrase),
                account: activeAccount,
                restoreHeight: UInt64(birthdayHeight),
                walletId: wallet.account.id,
                node: node,
                networkType: Self.networkType,
                reachabilityManager: reachabilityManager,
                logger: logger
            )

        default:
            throw AdapterError.unsupportedAccount
        }

        token = wallet.token
        transactionSource = wallet.transactionSource
        accountId = wallet.account.id
        self.activeAccountStorage = activeAccountStorage

        _balanceState = .connecting
        kit.delegate = self
    }

    func transactionRecord(fromTransaction transaction: TransactionInfo) -> MoneroTransactionRecord {
        let blockHeight = transaction.blockHeight > 0 ? Int(transaction.blockHeight) : nil

        switch transaction.type {
        case .outgoing, .sentToSelf:
            return MoneroOutgoingTransactionRecord(
                token: token,
                source: transactionSource,
                uid: transaction.uid,
                transactionHash: transaction.hash,
                transactionIndex: 0,
                blockHeight: blockHeight,
                confirmationsThreshold: Self.confirmationsThreshold,
                date: Date(timeIntervalSince1970: Double(transaction.timestamp)),
                fee: Decimal(transaction.fee) / coinRate,
                failed: transaction.isFailed,
                amount: Decimal(transaction.amount) / coinRate,
                to: transaction.recipientAddress,
                sentToSelf: transaction.type == TransactionType.sentToSelf,
                memo: transaction.memo,
                txSecretKey: transaction.txKey
            )
        case .incoming:
            return MoneroIncomingTransactionRecord(
                token: token,
                source: transactionSource,
                uid: transaction.uid,
                transactionHash: transaction.hash,
                transactionIndex: 0,
                blockHeight: blockHeight,
                confirmationsThreshold: Self.confirmationsThreshold,
                date: Date(timeIntervalSince1970: Double(transaction.timestamp)),
                fee: Decimal(transaction.fee) / coinRate,
                failed: transaction.isFailed,
                amount: Decimal(transaction.amount) / coinRate,
                from: nil,
                to: transaction.recipientAddress,
                memo: transaction.memo
            )
        }
    }

    private func moneroBalanceData(balanceInfo: BalanceInfo) -> MoneroBalanceData {
        MoneroBalanceData(
            all: Decimal(balanceInfo.all) / coinRate,
            unlocked: Decimal(balanceInfo.unlocked) / coinRate
        )
    }

    private func setBalanceState(_ state: AdapterState) {
        stateLock.withLock {
            _balanceState = state
            _syncing = state.syncing
        }

        balanceStateSubject.onNext(state)
    }

    /// Before the wallet opens, and right after an account switch until its address is derived, the kit has no
    /// receive address yet: that is loading, not an empty address.
    private static func depositAddressStatus(address: String) -> DataStatus<DepositAddress> {
        address.isEmpty ? .loading : .completed(DepositAddress(address))
    }

    private func adapterStateFromKit() -> AdapterState {
        Self.adapterState(kitState: kit.walletState)
    }

    static func adapterState(kitState: WalletState) -> AdapterState {
        switch kitState {
        case .connecting:
            return .connecting

        case .synced:
            return .synced

        case let .syncing(progress, remainingBlockCount):
            return .syncing(progress: min(99, progress), remaining: max(1, remainingBlockCount), lastBlockDate: nil)

        // A kit that has not run its start yet: a startup phase, not a failure.
        case .notSynced(error: .notStarted):
            return .connecting

        case let .notSynced(error):
            return .notSynced(error: error.moneroMessage)

        // The connection is there and the wallet is not open yet: the kit reports this when the connection comes (back)
        // while it opens the wallet, at launch too, and leaves it when the open ends. A startup phase as well: an
        // open that failed is reported again as its start error.
        case .idle(daemonReachable: true):
            return .connecting

        case .idle(daemonReachable: false):
            return .notSynced(error: AppError.noConnection.localizedDescription)
        }
    }

    var explorerTitle: String {
        "Blockchair"
    }

    func explorerUrl(transactionHash: String) -> String? {
        "https://blockchair.com/monero/transaction/\(transactionHash)"
    }

    func explorerUrl(address _: String) -> String? {
        ""
    }

    /// The kit's wallet calls throw `walletNotInitialized` while it holds no open wallet. That is rethrown as an error
    /// the screens can show, and a kit that will not open the wallet by itself is started again, as
    /// `MoneroWalletRecovery` sets out.
    private func withOpenWallet<T>(_ call: () throws -> T) throws -> T {
        do {
            let result = try call()
            walletOpenLock.withLock {
                notOpenSince = nil
                lastNotOpenAt = nil
            }
            return result
        } catch MoneroCoreError.walletNotInitialized {
            let state = kit.walletState
            let now = Date()

            let error = walletOpenLock.withLock { () -> MoneroWalletNotOpenError in
                if let lastNotOpenAt, now.timeIntervalSince(lastNotOpenAt) > Self.notOpenStreakGap {
                    notOpenSince = nil
                }
                lastNotOpenAt = now
                let since = notOpenSince ?? now
                notOpenSince = since

                let resolved = MoneroWalletRecovery.resolve(
                    stopped: stopped,
                    state: state,
                    sinceRecovery: lastRecoveryAt.map { now.timeIntervalSince($0) },
                    notOpenFor: now.timeIntervalSince(since)
                )

                switch resolved.action {
                case .none: ()
                case .start:
                    lastRecoveryAt = now
                    kit.start()
                case .restart:
                    lastRecoveryAt = now
                    // start() after it: the restart alone can leave the kit stopped, see MoneroWalletRecovery
                    kit.restart()
                    kit.start()
                }

                return resolved.error
            }

            throw error
        }
    }

    var isStopped: Bool {
        walletOpenLock.withLock { stopped }
    }

    /// The adapter that serves this wallet now: a node switch stops this one and puts another in its place. Only an
    /// adapter of the same account takes its place. After a switch to another wallet the token's adapter belongs to
    /// that wallet, and a screen opened for this one must fail, not spend from the other.
    func current(adapterManager: AdapterManager) -> MoneroAdapter {
        guard isStopped,
              let adapter = adapterManager.adapter(for: token) as? MoneroAdapter,
              adapter.accountId == accountId
        else {
            return self
        }

        return adapter
    }
}

extension MoneroAdapter: IAdapter {
    var isMainNet: Bool {
        true
    }

    var debugInfo: String {
        ""
    }

    /// The state is `.connecting` since init, and every later one comes from `walletStateDidChange`, on the kit's serial
    /// event queue. Reading the kit here would race that callback, and could put an older state over a newer one.
    func start() {
        kit.start()
    }

    func stop() {
        walletOpenLock.withLock {
            stopped = true
            kit.stop()
        }
    }

    func refresh() {
        kit.refresh()
    }

    func restart() {
        kit.restart()
    }

    var statusInfo: [(String, Any)] {
        kit.statusInfo
    }
}

extension MoneroAdapter: MoneroKitDelegate {
    func subAddressesUpdated(subaddresses _: [MoneroKit.SubAddress]) {
        depositAddressSubject.send(receiveAddressStatus)
    }

    func accountsUpdated(accounts: [MoneroKit.AccountInfo]) {
        resetActiveAccountIfUnknown(reported: accounts)
        accountsSubject.send(accounts)
    }

    func balanceDidChange(balanceInfo: MoneroKit.BalanceInfo) {
        moneroBalanceDataSubject.onNext(moneroBalanceData(balanceInfo: balanceInfo))
    }

    func walletStateDidChange(state _: MoneroKit.WalletState) {
        setBalanceState(adapterStateFromKit())
        lastBlockUpdatedSubject.onNext(())
    }

    func transactionsUpdated(inserted: [TransactionInfo], updated: [TransactionInfo]) {
        var records = [MoneroTransactionRecord]()

        for info in inserted {
            records.append(transactionRecord(fromTransaction: info))
        }
        for info in updated {
            records.append(transactionRecord(fromTransaction: info))
        }

        transactionRecordsSubject.onNext(records)
    }
}

extension MoneroAdapter {
    var accounts: [MoneroKit.AccountInfo] {
        kit.accounts
    }

    var activeAccountIndex: UInt32 {
        kit.activeAccount
    }

    /// Emits on the kit's event queue.
    var accountsPublisher: AnyPublisher<[MoneroKit.AccountInfo], Never> {
        accountsSubject.eraseToAnyPublisher()
    }

    /// Switching needs no kit restart: the wallet scans all accounts in one pass, so this only
    /// changes which account balances, addresses and transactions are reported.
    /// Balance, accounts and transactions re-emit through the kit's delegate callbacks on its
    /// serial event queue, and every subject is sent only from that queue, never from this thread.
    /// The balance, state and transaction subjects are RxSwift subjects, which must not receive
    /// concurrent events; `accountsSubject` is a Combine `PassthroughSubject`, which, sent from two
    /// threads, would deliver to its subscribers concurrently.
    /// The check, the saved selection and the kit switch are one step under `accountLock`, so the saved account is
    /// always the one the kit shows.
    func setActiveAccount(index: UInt32) {
        accountLock.withLock {
            _setActiveAccount(index: index)
        }
    }

    /// A persisted selection can point past the wallet's account list (e.g. after a fresh restore on a new device):
    /// fall back to the first account. Only when the kit does not know the account either, since a report can be
    /// older than an account the user just created. Checked under `accountLock`, so a pick made meanwhile is seen.
    private func resetActiveAccountIfUnknown(reported accounts: [MoneroKit.AccountInfo]) {
        guard !accounts.isEmpty else {
            return
        }

        accountLock.withLock {
            let activeAccount = kit.activeAccount

            guard !accounts.contains(where: { $0.index == activeAccount }),
                  !kit.accounts.contains(where: { $0.index == activeAccount })
            else {
                return
            }

            _setActiveAccount(index: 0)
        }
    }

    /// Called with `accountLock` held.
    private func _setActiveAccount(index: UInt32) {
        guard index != kit.activeAccount else { return }

        activeAccountStorage.setActiveAccount(accountId: accountId, index: Int(index))
        // The deposit address re-emits through the kit's subAddressesUpdated callback on its
        // serial event queue - nothing may be sent into the subjects from this thread.
        kit.setActiveAccount(index)
    }

    func createAccount(label: String?) throws -> MoneroKit.AccountInfo {
        try withOpenWallet { try kit.createAccount(label: label) }
    }

    func setAccountLabel(index: UInt32, label: String) throws {
        try withOpenWallet { try kit.setAccountLabel(accountIndex: index, label: label) }
    }
}

extension MoneroAdapter: IBalanceAdapter {
    var balanceStateUpdatedObservable: Observable<AdapterState> {
        balanceStateSubject.asObservable()
    }

    var balanceData: BalanceData {
        moneroBalanceData.balanceData
    }

    var balanceDataUpdatedObservable: Observable<BalanceData> {
        moneroBalanceDataSubject.map(\.balanceData).asObservable()
    }
}

extension MoneroAdapter {
    var moneroBalanceData: MoneroBalanceData {
        moneroBalanceData(balanceInfo: kit.balanceInfo)
    }

    var moneroBalanceDataObservable: Observable<MoneroBalanceData> {
        moneroBalanceDataSubject.asObservable()
    }

    var minimumSendAmount: Decimal {
        0.0
    }

    func estimateFee(amount: MoneroSendAmount, address: String, priority: MoneroKit.SendPriority) throws -> Decimal {
        let fee = try withOpenWallet {
            try kit.estimateFee(address: address, amount: convertToPiconero(amount: amount), priority: priority)
        }
        return Decimal(fee) / coinRate
    }

    @discardableResult func send(to address: String, amount: MoneroSendAmount, priority: MoneroKit.SendPriority, memo: String?, selectedKeyImages: [String]? = nil) throws -> [String] {
        try withOpenWallet {
            try kit.send(to: address, amount: convertToPiconero(amount: amount), priority: priority, memo: memo, selectedKeyImages: selectedKeyImages)
        }
    }

    /// Builds and signs the transaction and keeps it in the kit, which holds one at a time: a newer one, or a `send`,
    /// replaces it. Talks to the node for seconds - never call from the main thread.
    func prepareSend(to address: String, amount: MoneroSendAmount, priority: MoneroKit.SendPriority, memo: String?, selectedKeyImages: [String]? = nil) throws -> MoneroPreparedTransaction {
        let handle = try withOpenWallet {
            try kit.prepareSend(to: address, amount: convertToPiconero(amount: amount), priority: priority, memo: memo, selectedKeyImages: selectedKeyImages)
        }

        return MoneroPreparedTransaction(handle: handle, owner: preparedSendOwner)
    }

    /// Takes the wallet mutex - never call from the main thread.
    func unspentOutputs() throws -> [MoneroKit.UnspentOutput] {
        try withOpenWallet { try kit.unspentOutputs() }
    }

    /// Timestamps of known transactions by hash, for labeling outputs in the selection UI.
    /// Throws when the transactions cannot be read, so the caller keeps the timestamps it has.
    func transactionTimestamps() throws -> [String: Int] {
        let transactions = try kit.fetchTransactions(descending: true, type: nil, limit: nil)
        return Dictionary(transactions.map { ($0.hash, $0.timestamp) }, uniquingKeysWith: { first, _ in first })
    }

    func subaddress(index: Int) -> String? {
        kit.usedAddresses.first { $0.index == index }?.address
    }

    func convertToPiconero(amount: MoneroSendAmount) throws -> SendAmount {
        try Self.convertToPiconero(amount: amount, coinRate: coinRate)
    }

    /// Throws `MoneroWalletError.invalidAmount` unless the rounded value is in `1...Int.max`: a wrapped or zero value
    /// would reach the kit as another amount, or as a sweep.
    static func convertToPiconero(amount: MoneroSendAmount, coinRate: Decimal) throws -> SendAmount {
        switch amount {
        case .all:
            return .all
        case let .value(value):
            let coinValue: Decimal = value * coinRate
            let handler = NSDecimalNumberHandler(roundingMode: .plain, scale: Int16(truncatingIfNeeded: 0), raiseOnExactness: false, raiseOnOverflow: false, raiseOnUnderflow: false, raiseOnDivideByZero: false)
            let rounded = NSDecimalNumber(decimal: coinValue).rounding(accordingToBehavior: handler)

            // The digits of an integral value; Int(_:) is nil above Int.max, where `intValue` wraps.
            guard let piconeroValue = Int(rounded.stringValue), piconeroValue >= 1 else {
                throw MoneroWalletError.invalidAmount
            }

            return .value(piconeroValue)
        }
    }
}

extension MoneroAdapter: MoneroPreparedSendBackend {
    var preparedSendOwner: MoneroPreparedSendOwner {
        MoneroPreparedSendOwner(adapterId: instanceId, accountId: accountId)
    }

    func prepare(_ request: MoneroSendRequest) throws -> MoneroPreparedTransaction {
        try prepareSend(to: request.address, amount: request.amount, priority: request.priority, memo: request.memo, selectedKeyImages: request.selectedKeyImages)
    }

    /// Broadcasts the transaction as it was built. Only one this adapter prepared: the kit of another adapter does not
    /// know it, and would report its outcome as unknown. The kit's errors are thrown as they are
    /// (`MoneroPreparedSendRules.failureAction`); a kit that was stopped meanwhile reports `walletClosed`.
    /// Waits for the wallet and the node - never call from the main thread.
    func commit(_ prepared: MoneroPreparedTransaction) throws -> [String] {
        try kit.commit(prepared.handle(for: preparedSendOwner))
    }

    /// Frees a prepared transaction that will not be sent. Returns at once.
    func discard(_ prepared: MoneroPreparedTransaction) {
        guard let handle = try? prepared.handle(for: preparedSendOwner) else {
            return
        }

        kit.discard(handle)
    }
}

extension MoneroAdapter: ITransactionsAdapter {
    func rawTransaction(hash _: String) -> String? {
        nil
    }

    var lastBlockInfo: LastBlockInfo? {
        LastBlockInfo(height: Int(kit.lastBlockInfo), timestamp: nil)
    }

    var syncingObservable: Observable<Void> {
        balanceStateSubject.map { _ in () }
    }

    var lastBlockUpdatedObservable: Observable<Void> {
        lastBlockUpdatedSubject.asObservable()
    }

    var additionalTokenQueries: [TokenQuery] {
        []
    }

    func transactionsObservable(token _: Token?, filter: TransactionTypeFilter, address _: String?) -> Observable<[TransactionRecord]> {
        transactionRecordsSubject.asObservable()
            .map { transactions in
                transactions.compactMap { transaction -> TransactionRecord? in
                    switch (transaction, filter) {
                    case (_, .all): return transaction
                    case (is MoneroIncomingTransactionRecord, .incoming): return transaction
                    case (is MoneroOutgoingTransactionRecord, .outgoing): return transaction
                    case let (tx as MoneroOutgoingTransactionRecord, .incoming): return tx.sentToSelf ? transaction : nil
                    default: return nil
                    }
                }
            }
            .filter { !$0.isEmpty }
    }

    func transactionsSingle(paginationData: String?, token _: Token?, filter: TransactionTypeFilter, address _: String?, limit: Int) -> Single<[TransactionRecord]> {
        let moneroFilter: TransactionFilterType?
        switch filter {
        case .all: moneroFilter = nil
        case .incoming: moneroFilter = .incoming
        case .outgoing: moneroFilter = .outgoing
        default: return Single.just([])
        }

        // A failed read is an error, not an empty page: the transaction list keeps the rows it has.
        do {
            let transactions = try kit.fetchTransactions(fromHash: paginationData, descending: true, type: moneroFilter, limit: limit).map {
                transactionRecord(fromTransaction: $0)
            }

            return Single.just(transactions)
        } catch {
            return Single.error(error)
        }
    }

    func allTransactionsAfter(paginationData _: String?) -> Single<[TransactionRecord]> {
        Single.just([])
    }
}

extension MoneroAdapter: IDepositAdapter {
    var receiveAddress: DepositAddress {
        DepositAddress(kit.receiveAddress)
    }

    var receiveAddressStatus: DataStatus<DepositAddress> {
        Self.depositAddressStatus(address: kit.receiveAddress)
    }

    var receiveAddressPublisher: AnyPublisher<DataStatus<DepositAddress>, Never> {
        depositAddressSubject.eraseToAnyPublisher()
    }

    var usedAddresses: [UsedAddress] {
        kit.usedAddresses.map {
            UsedAddress(index: $0.index, address: $0.address, explorerUrl: nil, transactionsCount: $0.transactionsCount)
        }
    }
}

extension MoneroAdapter {
    struct MoneroBalanceData {
        let all: Decimal
        let unlocked: Decimal

        var balanceData: BalanceData {
            BalanceData(total: all, available: unlocked)
        }
    }
}

extension MoneroAdapter {
    static func clear(except excludedWalletIds: [String]) throws {
        try Kit.removeAll(except: excludedWalletIds)
    }

    static func wallet(accountType: AccountType) -> MoneroWallet? {
        switch accountType {
        case let .mnemonic(words, passphrase, _): return .bip39(seed: words, passphrase: passphrase)
        case let .moneroMnemonic(words, passphrase): return .legacy(seed: words, passphrase: passphrase)
        case let .moneroWatchAccount(address, viewKey): return .watch(address: address, viewKey: viewKey)
        default: return nil
        }
    }

    static func wallet(secret: borrowing AccountSecret) -> MoneroWallet? {
        switch copy secret {
        case let .mnemonic(words, passphrase, _): return .bip39(seed: words, passphrase: passphrase)
        case let .moneroMnemonic(words, passphrase): return .legacy(seed: words, passphrase: passphrase)
        default: return nil
        }
    }

    static func keyPair(wallet: MoneroWallet, isPrivate: Bool) -> MoneroKeyPair? {
        guard let spendKey = try? Kit.key(wallet: wallet, privateKey: isPrivate, spendKey: true), !spendKey.isEmpty,
              let viewKey = try? Kit.key(wallet: wallet, privateKey: isPrivate, spendKey: false), !viewKey.isEmpty
        else {
            return nil
        }

        return MoneroKeyPair(spendKey: spendKey, viewKey: viewKey)
    }

    static func address(accountType: AccountType) -> String {
        switch accountType {
        case let .mnemonic(words, passphrase, _):
            return (try? Kit.address(wallet: .bip39(seed: words, passphrase: passphrase), account: 0, index: 1)) ?? ""

        case let .moneroMnemonic(words, passphrase):
            return (try? Kit.address(wallet: .legacy(seed: words, passphrase: passphrase), account: 0, index: 1)) ?? ""

        case let .moneroWatchAccount(address, viewKey):
            return (try? Kit.address(wallet: .watch(address: address, viewKey: viewKey), account: 0, index: 0)) ?? ""

        default: return ""
        }
    }
}

enum MoneroSendAmount: Equatable {
    case value(Decimal)
    case all(Decimal)

    var value: Decimal {
        switch self {
        case let .all(value): return value
        case let .value(value): return value
        }
    }
}

extension MoneroKit.SendPriority {
    static func from(string: String) -> MoneroKit.SendPriority? {
        switch string {
        case MoneroKit.SendPriority.default.description:
            return MoneroKit.SendPriority.default
        case MoneroKit.SendPriority.low.description:
            return MoneroKit.SendPriority.low
        case MoneroKit.SendPriority.medium.description:
            return MoneroKit.SendPriority.medium
        case MoneroKit.SendPriority.high.description:
            return MoneroKit.SendPriority.high
        default:
            return nil
        }
    }

    var description: String {
        switch self {
        case .default:
            return String(localized: "monero.priority.default", bundle: .module)
        case .low:
            return String(localized: "monero.priority.low", bundle: .module)
        case .medium:
            return String(localized: "monero.priority.medium", bundle: .module)
        case .high:
            return String(localized: "monero.priority.high", bundle: .module)
        }
    }

    var level: ValueLevel {
        switch self {
        case .low, .high:
            return .warning
        case .medium, .default:
            return .regular
        }
    }
}
