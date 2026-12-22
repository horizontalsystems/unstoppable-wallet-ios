import Combine
import Foundation
import HsToolKit
import RxSwift
import WalletCore
import ZODLSwiftWalletSDK

/// What the wallet's single Zcash account is opened from: a seed syncs and spends, a viewing key only syncs
enum ZcashAccountKeys {
    case seed([UInt8])
    case viewingKey(String)

    /// Only a seed holds a spending key: a viewing key never builds, signs or rebroadcasts a transaction
    var canSpend: Bool {
        if case .seed = self {
            return true
        }
        return false
    }

    /// ZIP-32 account 0 of a seed: the one account the adapter syncs, and the one Public Keys shows
    static func accountZeroKeys(seed: [UInt8], networkType: NetworkType) -> (spending: UnifiedSpendingKey, viewing: UnifiedFullViewingKey)? {
        let tool = DerivationTool(networkType: networkType)
        guard let spendingKey = try? tool.deriveUnifiedSpendingKey(seed: seed, accountIndex: .zero),
              let viewingKey = try? tool.deriveUnifiedFullViewingKey(from: spendingKey)
        else {
            return nil
        }

        return (spendingKey, viewingKey)
    }
}

class ZcashSyncService {
    private let synchronizer: Synchronizer
    private let initializer: Initializer
    private let network: ZcashNetwork
    private let keys: ZcashAccountKeys
    private(set) var birthday: BlockHeight
    private let initMode: ZcashInitMode
    private let queue: DispatchQueue
    private let logger: HsToolKit.Logger?

    private let balanceService: ZcashBalanceService
    private let historyService: ZcashHistoryService
    private let sendService: ZcashSendService
    private let migrator: ZcashMigrator

    private var cancellables: [AnyCancellable] = []
    private var deferredStopCancellable: AnyCancellable?
    private var resubmitTask: Task<Void, Never>? // main-confined; dedupes concurrent startSynchronizer kicks
    private var resubmitWhenHeightIsAvailable = false // queue-confined with `sync(state:)`
    private var stallTask: Task<Void, Never>? // queue-confined; single-flight, cancelled on background
    private var stallRebuildsThisForeground = 0
    private var stallAutoSelectRequested = false
    private var lifecycleGeneration = 0 // bumped on background so a stale rebuild result is ignored
    private let stallSignalSubject = PassthroughSubject<Void, Never>()

    weak var endpointService: ZcashEndpointService?

    private let lastBlockUpdatedSubject = PublishSubject<Void>()
    // Combine is primary; the Rx subject stays only to bridge the IBalanceAdapter contract
    // (AppManager's parallel-pair idiom).
    private let balanceStateSubject = PublishSubject<AdapterState>()
    private let balanceStateUpdatedSubject = PassthroughSubject<AdapterState, Never>()
    let addressReadiness = CurrentValueSubject<ZcashShieldedAddress.Readiness, Never>(.waiting)
    private let depositAddressSubject = PassthroughSubject<DataStatus<DepositAddress>, Never>()

    private var started = false
    private(set) var stallState: StallState = .none
    private var lastSyncProgress: Float = 0
    private(set) var lastBlockHeight: Int = 0 {
        didSet {
            historyService.lastBlockHeight = lastBlockHeight
        }
    }

    private(set) var areFundsSpendable: Bool = false
    private(set) var syncing: Bool = true

    private(set) var accountId: AccountUUID?
    private(set) var uAddress: UnifiedAddress?
    private(set) var tAddress: TransparentAddress?
    private(set) var viewingKey: UnifiedFullViewingKey? // this being a single account does not need to be an array
    private(set) var spendingKey: UnifiedSpendingKey?

    /// The seed the account was opened from, for the one operation that needs more than the spending key: a
    /// payment that spends post-quantum funds. Nil for a view-only account.
    var seed: [UInt8]? {
        if case let .seed(seed) = keys {
            return seed
        }
        return nil
    }

    private(set) var synchronizerState: SynchronizerState? {
        didSet {
            lastBlockUpdatedSubject.onNext(())
            balanceService.sync(synchronizerState: synchronizerState, accountId: accountId, lastBlockHeight: lastBlockHeight)
        }
    }

    private(set) var state: ZCashAdapterState = .idle {
        didSet {
            balanceStateUpdatedSubject.send(state.adapterState)
            balanceStateSubject.onNext(state.adapterState)
            syncing = state.adapterState.syncing
        }
    }

    init(
        synchronizer: Synchronizer,
        initializer: Initializer,
        network: ZcashNetwork,
        keys: ZcashAccountKeys,
        birthday: BlockHeight,
        initMode: ZcashInitMode,
        queue: DispatchQueue,
        balanceService: ZcashBalanceService,
        historyService: ZcashHistoryService,
        sendService: ZcashSendService,
        migrator: ZcashMigrator,
        logger: HsToolKit.Logger?
    ) {
        self.synchronizer = synchronizer
        self.initializer = initializer
        self.network = network
        self.keys = keys
        self.birthday = birthday
        self.initMode = initMode
        self.queue = queue
        self.balanceService = balanceService
        self.historyService = historyService
        self.sendService = sendService
        self.migrator = migrator
        self.logger = logger

        // subscribe on sync states
        synchronizer
            .stateStream
            .throttle(for: .seconds(0.3), scheduler: queue, latest: true)
            .sink(receiveValue: { [weak self] state in self?.sync(state: state) })
            .store(in: &cancellables)

        // subscribe on new transactions
        synchronizer
            .eventStream
            .receive(on: queue)
            .sink(receiveValue: { [weak self] event in
                self?.historyService.sync(event: event)
                if case let .syncStalled(attempt, gaveUp) = event {
                    self?.handleStall(attempt: attempt, gaveUp: gaveUp)
                }
            })
            .store(in: &cancellables)

        ZcashPlugin.shared.appManager.didEnterBackgroundPublisher
            .sink { [weak self] in self?.didEnterBackground() }
            .store(in: &cancellables)
    }

    deinit {
        // capture the synchronizer strongly: a weak-self task in deinit never runs the stop
        let synchronizer = synchronizer
        let logger = logger
        Task {
            synchronizer.stop()
            logger?.log(level: .debug, message: "Synchronizer Was Stopped")
        }
    }

    var lastBlockUpdatedObservable: Observable<Void> {
        lastBlockUpdatedSubject.asObservable()
    }

    var balanceStateUpdatedObservable: Observable<AdapterState> {
        balanceStateSubject.asObservable()
    }

    var stallSignalPublisher: AnyPublisher<Void, Never> {
        stallSignalSubject.eraseToAnyPublisher()
    }

    var balanceStateUpdatedPublisher: AnyPublisher<AdapterState, Never> {
        balanceStateUpdatedSubject.eraseToAnyPublisher()
    }

    var receiveAddressPublisher: AnyPublisher<DataStatus<DepositAddress>, Never> {
        depositAddressSubject.eraseToAnyPublisher()
    }

    var isPreparing: Bool {
        state.isPrepairing
    }

    func start() {
        cancelDeferredStop()
        // the params only build transactions, which a viewing key never does
        if keys.canSpend {
            warmUpSaplingParams()
        }
        prepare(keys: keys, walletBirthday: birthday, initMode: initMode)
    }

    func stop() {
        synchronizer.stop()
        logger?.log(level: .debug, message: "Synchronizer will stop")
    }

    func refresh() {
        cancelDeferredStop()
        queue.async { [weak self] in
            guard let self else { return }
            // pull-to-refresh after a terminal stall: the user asked, so the rebuild budget resets
            if stallState == .terminal {
                stallRebuildsThisForeground = 0
                stallState = .none
                if !startStallRebuild() {
                    startSynchronizerOnQueue()
                }
            } else {
                startSynchronizerOnQueue()
            }
        }
    }

    /// Pre-warm sapling params unconditionally: the SDK sync-time download is gated by
    /// sapling/transparent balances only, so a wallet with orchard-only funds would pay
    /// the ~50 MB download synchronously inside its first send. Idempotent: validates and
    /// returns when the files are already on disk.
    private func warmUpSaplingParams() {
        Task { [logger] in
            do {
                try await SaplingParameterDownloader.downloadParamsIfnotPresent(
                    retryEnabled: true,
                    spendURL: ZcashFileStore.spendParamsURL(),
                    spendSourceURL: SaplingParamsSourceURL.default.spendParamFileURL,
                    outputURL: ZcashFileStore.outputParamsURL(),
                    outputSourceURL: SaplingParamsSourceURL.default.outputParamFileURL,
                    logger: OSLogger(logLevel: .error)
                )
            } catch {
                // send path re-downloads just-in-time, so failure here only loses the pre-warm
                logger?.log(level: .error, message: "Sapling params pre-warm failed: \(error)")
            }
        }
    }

    private func prepare(keys: ZcashAccountKeys, walletBirthday: BlockHeight, initMode: ZcashInitMode) {
        queue.async { [weak self] in
            guard let self, !state.isPrepairing else {
                return
            }
            state = .preparing

            addressReadiness.send(.waiting)
            depositAddressSubject.send(.loading)
            let networkType = network.networkType
            let queue = queue
            Task { [weak self, synchronizer] in
                do {
                    let seedData: [UInt8]?
                    let unifiedSpendingKey: UnifiedSpendingKey?
                    let unifiedViewingKey: UnifiedFullViewingKey

                    switch keys {
                    case let .seed(seed):
                        guard let derived = ZcashAccountKeys.accountZeroKeys(seed: seed, networkType: networkType) else {
                            throw ZcashWalletError.cantCreateKeys
                        }

                        (seedData, unifiedSpendingKey, unifiedViewingKey) = (seed, derived.spending, derived.viewing)
                    case let .viewingKey(ufvk):
                        guard let viewingKey = try? UnifiedFullViewingKey(encoding: ufvk, network: networkType) else {
                            throw ZcashWalletError.cantCreateKeys
                        }

                        (seedData, unifiedSpendingKey, unifiedViewingKey) = (nil, nil, viewingKey)
                    }

                    queue.async { [weak self] in
                        self?.spendingKey = unifiedSpendingKey
                        self?.viewingKey = unifiedViewingKey
                    }

                    let sdkBirthday: BlockHeight? = initMode == .newWallet ? nil : walletBirthday
                    // without a seed the SDK opens the database with no account; the viewing key is imported below
                    let result = try await synchronizer.prepare(with: seedData, walletBirthday: sdkBirthday, name: "", keySource: nil)
                    switch result {
                    case .seedRequired, .seedNotRelevant:
                        throw ZcashWalletError.seedRequired
                    case .success:
                        break
                    }

                    var account = try await synchronizer.listAccounts().first
                    if account == nil, seedData == nil {
                        // first open of a view-only wallet: the import must happen before start() so the
                        // first sync scans from its birthday
                        _ = try await synchronizer.importAccount(
                            ufvk: unifiedViewingKey.stringEncoded,
                            seedFingerprint: nil,
                            zip32AccountIndex: nil,
                            purpose: .viewOnly,
                            name: "",
                            keySource: nil,
                            birthday: walletBirthday
                        )
                        account = try await synchronizer.listAccounts().first
                    }

                    guard let account else {
                        throw ZcashWalletError.noReceiveAddress
                    }

                    self?.logger?.log(level: .debug, message: "Successful prepared!")
                    guard let uAddress = try? await synchronizer.getUnifiedAddress(accountUUID: account.id) else {
                        throw ZcashWalletError.noReceiveAddress
                    }

                    // no Sapling receiver required: ZIP 219 moves new addresses off Sapling.
                    // a viewing key may leave out the transparent component, and then has no transparent address
                    let tAddress = try? await synchronizer.getTransparentAddress(accountUUID: account.id)
                    if tAddress == nil, keys.canSpend {
                        throw ZcashWalletError.noReceiveAddress
                    }

                    queue.async { [weak self] in
                        self?.accountId = account.id
                        self?.uAddress = uAddress
                        self?.tAddress = tAddress
                        // a view-only account cannot sign the migration
                        self?.migrator.engine = unifiedSpendingKey.map {
                            ZcashMigrationEngine(synchronizer: synchronizer, accountUUID: account.id, spendingKey: $0, endpointService: self?.endpointService)
                        }

                        self?.depositAddressSubject.send(.completed(DepositAddress(uAddress.stringEncoded)))
                        self?.addressReadiness.send(.prepared)
                    }

                    self?.logger?.log(level: .debug, message: "Successful get address for 0 account! \(uAddress.stringEncoded)")

                    let transactionPool = ZcashTransactionPool(accountId: account.id, synchronizer: synchronizer)
                    await self?.historyService.initialize(transactionPool: transactionPool)

                    let height = try await synchronizer.latestHeight()

                    queue.async { [weak self] in
                        guard let self else { return }
                        // the SDK snaps a nil/new birthday to a checkpoint of its own choice
                        birthday = initializer.walletBirthday
                        lastBlockHeight = height
                        lastBlockUpdatedSubject.onNext(())
                        finishPrepare()
                    }
                } catch {
                    queue.async { [weak self] in
                        self?.setPreparing(error: error)
                    }
                }
            }
        }
    }

    private func setPreparing(error: Error) {
        addressReadiness.send(.failed)
        state = .notSynced(error: error)
        logger?.log(level: .error, message: "Has preparing error! \(error)")
    }

    private func finishPrepare() {
        state = .idle

        logger?.log(level: .debug, message: "Start kit after finish preparing!")

        startSynchronizer()
    }

    func startSynchronizer() {
        queue.async { [weak self] in
            self?.startSynchronizerOnQueue()
        }
    }

    private func startSynchronizerOnQueue() {
        guard !state.isPrepairing else { // postpone start library until preparing will finish
            logger?.log(level: .debug, message: "Can't start because preparing!")
            return
        }

        // `.unprepared` with an address means a wipe failed after tearing the synchronizer
        // down: start() would only throw notPrepared, so re-prepare instead — this makes
        // pull-to-refresh and foregrounding recover the wallet without an app restart.
        if uAddress == nil || synchronizer.latestState.syncStatus == .unprepared {
            logger?.log(level: .debug, message: "Not prepared, try to prepare kit again!")
            prepare(keys: keys, walletBirthday: birthday, initMode: initMode)

            return
        }

        // Sapling parameters are downloaded by the SDK on demand
        // (conditionally during sync when balance > 0, and just-in-time before any spend).
        logger?.log(level: .debug, message: "Start syncing kit!")
        syncMain()

        resubmitWhenHeightIsAvailable = true
    }

    private func schedulePendingResubmission() {
        // a viewing key also sees the owner's unmined spends; rebroadcasting them would tie this device to that wallet
        guard keys.canSpend else {
            return
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, resubmitTask == nil else { return }

            resubmitTask = Task { [weak self] in
                await self?.sendService.resubmitPendingTransactions()
                DispatchQueue.main.async { [weak self] in self?.resubmitTask = nil }
            }
        }
    }

    private func didEnterBackground() {
        queue.async { [weak self] in
            guard let self else { return }
            stallTask?.cancel()
            stallTask = nil
            stallRebuildsThisForeground = 0
            stallAutoSelectRequested = false
            lifecycleGeneration += 1
            if stallState == .rebuilding {
                stallState = .none
            }
        }

        let backgroundTaskManager = ZcashPlugin.shared.backgroundTaskManager

        // subscribe BEFORE checking activity: a critical section completing in between still triggers stop()
        deferredStopCancellable = backgroundTaskManager.criticalCompletedPublisher
            .first()
            .sink { [weak self] in
                self?.stop()
            }

        guard backgroundTaskManager.isCriticalActive else {
            deferredStopCancellable = nil
            stop()
            return
        }
        // send in flight: let the critical window finish the broadcast, the sink above stops after it
    }

    /// foreground resume goes through refresh() (start() only on creation) — deferred stop must not kill a live sync.
    /// deferredStopCancellable is main-confined: start()/refresh() arrive on background queues, subscription and fire are on main
    private func cancelDeferredStop() {
        DispatchQueue.main.async { [weak self] in
            self?.deferredStopCancellable = nil
        }
    }

    private func syncMain() {
        queue.async { [weak self] in
            self?.sync()
        }
    }

    private func sync() {
        balanceService.sync(synchronizerState: synchronizerState, accountId: accountId, lastBlockHeight: lastBlockHeight)

        fixPendingTransactionsIfNeeded { [weak self] in
            self?.logger?.log(level: .debug, message: "\(Date()) Try to start synchronizer :by Thread:\(Thread.current)")
            Task { [weak self] in
                do {
                    try await self?.synchronizer.start(retry: true)
                } catch {
                    self?.queue.async { [weak self] in
                        self?.state = .notSynced(error: error)
                    }
                }
            }
        }
    }

    private func sync(state: SynchronizerState) {
        synchronizerState = state

        if resubmitWhenHeightIsAvailable, state.latestBlockHeight > 0 {
            resubmitWhenHeightIsAvailable = false
            schedulePendingResubmission()
        }

        switch state.syncStatus {
        case .upToDate, .syncing:
            started = true
            lastBlockHeight = max(state.latestBlockHeight, lastBlockHeight)
            if accountId != nil, lastBlockHeight > 0 {
                if case .upToDate = state.syncStatus {
                    addressReadiness.send(.synced)
                } else {
                    addressReadiness.send(.syncing)
                }
            }
            logger?.log(level: .debug, message: "State: \(state.syncStatus) | masked: \(state.isSpendableMasked) | height: \(lastBlockHeight)")
            lastBlockUpdatedSubject.onNext(())
            if case .upToDate = state.syncStatus {
                checkFailingTransactions()
            }
        case let .error(error):
            // a disconnect before the first sync keeps the engine "not started" (maps to .idle)
            if (error as? ZcashError) != .synchronizerDisconnected {
                started = true
            }
            logger?.log(level: .error, message: "State: Error: \(error)")
        case .unprepared, .stopped:
            logger?.log(level: .debug, message: "State: Disconnected")
        }

        // any real progress or a synced tip ends a stall episode
        switch state.syncStatus {
        case .upToDate:
            stallState = .none
        case let .syncing(progress, _) where progress > lastSyncProgress:
            stallState = .none
        default:
            break
        }
        if case let .syncing(progress, _) = state.syncStatus {
            lastSyncProgress = progress
        }

        // prepare owns the state until it finishes or fails: the SDK publishes a snapshot from inside
        // prepare, and ending `.preparing` there would let a refresh start a second prepare (and a
        // second viewing-key import) while the first is still running
        guard !self.state.isPrepairing else {
            return
        }

        let mapped = Self.mapState(Snapshot(state: state), started: started, lastBlockHeight: lastBlockHeight, stallTerminal: stallState == .terminal)
        let spendableChanged = mapped.effectiveSpendable != areFundsSpendable
        // assigned before the state publish so the send gate reads the new value with the new state
        areFundsSpendable = mapped.effectiveSpendable

        if mapped.state != self.state {
            self.state = mapped.state
        } else if spendableChanged {
            // a pure spendable flip republishes the same state so the send gate re-evaluates
            balanceStateUpdatedSubject.send(self.state.adapterState)
            balanceStateSubject.onNext(self.state.adapterState)
        }
    }

    private func checkFailingTransactions() {
        historyService.reSyncPending()
    }

    private func fixPendingTransactionsIfNeeded(completion: (() -> Void)? = nil) {
        // check if we need to perform the fix or leave
        // get all the pending transactions
        guard !ZcashPlugin.shared.settings.alwaysPendingRewind else {
            completion?()
            return
        }

        Task {
            let txs = await synchronizer.transactions.filter { overview in overview.minedHeight == nil }
            // fetch the first one that's reported to be unmined
            guard let firstUnmined = txs.filter({ $0.minedHeight == nil }).first else {
                ZcashPlugin.shared.settings.alwaysPendingRewind = true
                completion?()
                return
            }

            queue.async { [weak self] in
                self?.rewind(unmined: firstUnmined, completion: completion)
            }
        }
    }

    private func rewind(unmined: ZcashTransaction.Overview, completion: (() -> Void)? = nil) {
        synchronizer
            .rewind(.transaction(unmined))
            .receive(on: queue)
            .sink(receiveCompletion: { [weak self] result in
                      switch result {
                      case .finished:
                          ZcashPlugin.shared.settings.alwaysPendingRewind = true
                          completion?()
                      case .failure:
                          self?.rewindQuick(completion: completion)
                      }
                  },
                  receiveValue: { _ in })
            .store(in: &cancellables)
    }

    private func rewindQuick(completion: (() -> Void)? = nil) {
        synchronizer
            .rewind(.quick)
            .receive(on: queue)
            .sink(receiveCompletion: { [weak self] result in
                      switch result {
                      case .finished:
                          ZcashPlugin.shared.settings.alwaysPendingRewind = true
                          self?.logger?.log(level: .debug, message: "rewind Successful")
                          completion?()
                      case let .failure(error):
                          self?.state = .notSynced(error: error)
                          completion?()
                          self?.logger?.log(level: .error, message: "attempt to fix pending transactions failed with error: \(error)")
                      }
                  },
                  receiveValue: { _ in })
            .store(in: &cancellables)
    }

    /// The SDK's wipe is self-serializing: called mid-sync it registers an after-sync hook,
    /// stops the processor and wipes once the loop has fully wound down; called idle it wipes
    /// immediately. Stopping manually and waiting for a `.stopped` emission here used to hang
    /// forever on an idle synchronizer (the event is only produced by cancelling a running
    /// sync loop) and raced the SDK's own teardown when sync was active.
    func wipe() -> AnyPublisher<Void, Error> {
        let logger = logger
        let migrator = migrator
        let balanceService = balanceService

        return synchronizer.wipe()
            .handleEvents(receiveCompletion: { completion in
                switch completion {
                case .finished:
                    // Cleared only on success: a failed wipe leaves the wallet data in
                    // place, and the cached balance / migration markers must stay consistent with it.
                    migrator.clearOnWipe()
                    balanceService.clearOnWipe()
                    logger?.log(level: .debug, message: "[ZcashAdapter] wipe: completed successfully")
                case let .failure(error):
                    logger?.log(level: .error, message: "[ZcashAdapter] wipe: completed with error: \(error)")
                }
            })
            .eraseToAnyPublisher()
    }
}

extension ZcashSyncService {
    enum StallAction: Equatable {
        case none
        case requestAutoSelect
        case rebuild
        case terminal
    }

    static let maxStallRebuildsPerForeground = 2

    /// attempt >= 2 (the SDK already restarted once) asks node auto-select for a healthier server;
    /// gaveUp rebuilds the engine ourselves within a per-foreground budget, then goes terminal.
    static func stallAction(attempt: Int, gaveUp: Bool, isActive: Bool, autoSelectEnabled: Bool, rebuildsThisForeground: Int, alreadyRequestedAutoSelect: Bool) -> StallAction {
        guard isActive else { return .none }
        if gaveUp {
            return rebuildsThisForeground < maxStallRebuildsPerForeground ? .rebuild : .terminal
        }
        guard attempt >= 2, autoSelectEnabled, !alreadyRequestedAutoSelect else { return .none }
        return .requestAutoSelect
    }

    private func handleStall(attempt: Int, gaveUp: Bool) {
        let action = Self.stallAction(
            attempt: attempt,
            gaveUp: gaveUp,
            isActive: ZcashPlugin.shared.appManager.isActive,
            autoSelectEnabled: ZcashPlugin.shared.nodeManager.autoSelectEnabled,
            rebuildsThisForeground: stallRebuildsThisForeground,
            alreadyRequestedAutoSelect: stallAutoSelectRequested
        )
        logger?.log(level: .error, message: "Sync stalled: attempt=\(attempt) gaveUp=\(gaveUp) -> \(action)")

        switch action {
        case .none:
            break
        case .requestAutoSelect:
            stallAutoSelectRequested = true
            stallSignalSubject.send()
        case .rebuild:
            stallRebuildsThisForeground += 1
            startStallRebuild()
        case .terminal:
            setStallTerminal()
        }
    }

    private func setStallTerminal() {
        stallState = .terminal
        state = .notSynced(error: ZcashAppError(reason: .syncStalled))
    }

    /// false when a rebuild is already in flight: the caller falls back to a plain start
    @discardableResult
    private func startStallRebuild() -> Bool {
        guard stallTask == nil, let endpointService else { return false }
        stallState = .rebuilding
        let generation = lifecycleGeneration
        let queue = queue

        stallTask = Task { [weak self] in
            // a task cancelled on background may outlive the next foreground's rebuild: clear only our own slot
            defer { queue.async {
                [weak self] in if self?.lifecycleGeneration == generation {
                    self?.stallTask = nil
                }
            } }
            do {
                try await endpointService.rebuild(at: endpointService.currentEndpoint)
            } catch is CancellationError {
                return
            } catch {
                queue.async { [weak self] in
                    guard let self, lifecycleGeneration == generation else { return }
                    // a guard held by a send for the whole wait is not a failed rebuild
                    if (error as? ZcashAppError)?.reason == .sendInProgress {
                        stallState = .none
                    } else {
                        setStallTerminal()
                    }
                }
                return
            }
            queue.async { [weak self] in
                guard let self, lifecycleGeneration == generation else { return }
                stallState = .none
            }
        }
        return true
    }
}

extension ZcashSyncService {
    enum StallState {
        case none
        case rebuilding
        case terminal
    }

    struct Snapshot: Equatable {
        let syncStatus: SyncStatus
        let isSpendableMasked: Bool
        let isRecovering: Bool
        let latestHeight: Int
        /// height below which every block has been scanned; 0 until the SDK reports one
        let scannedHeight: Int

        init(syncStatus: SyncStatus, isSpendableMasked: Bool, isRecovering: Bool, latestHeight: Int, scannedHeight: Int = 0) {
            self.syncStatus = syncStatus
            self.isSpendableMasked = isSpendableMasked
            self.isRecovering = isRecovering
            self.latestHeight = latestHeight
            self.scannedHeight = scannedHeight
        }

        init(state: SynchronizerState) {
            self.init(syncStatus: state.syncStatus, isSpendableMasked: state.isSpendableMasked, isRecovering: state.isRecovering, latestHeight: state.latestBlockHeight, scannedHeight: state.fullyScannedHeight)
        }
    }

    struct Mapped: Equatable {
        let state: ZCashAdapterState
        let effectiveSpendable: Bool
    }

    /// Pure mapping of one SDK snapshot; the caller applies side effects (heights, started flag).
    static func mapState(_ snapshot: Snapshot, started: Bool, lastBlockHeight: Int, stallTerminal: Bool) -> Mapped {
        var state: ZCashAdapterState
        var spendable = false

        switch snapshot.syncStatus {
        case .unprepared:
            state = started ? .syncing(progress: nil, remaining: nil, lastBlockDate: nil) : .idle
        case .stopped:
            state = .syncing(progress: nil, remaining: nil, lastBlockDate: nil)
        case .upToDate:
            state = .synced
            spendable = true
        case let .syncing(progress, areFundsSpendable):
            spendable = areFundsSpendable
            // Progress 0 (nothing scanned yet) and progress 1 (pre-scan housekeeping) carry no
            // usable numbers: show an indeterminate spinner. The remaining count scales the
            // still-unscanned range by the progress, not the range from the birthday: progress
            // covers the current catch-up only, and during a recent-first recovery the fully
            // scanned height stays near the birthday until the old blocks are done.
            if !progress.isFinite || progress <= 0 || progress >= 1 {
                state = .syncing(progress: nil, remaining: nil, lastBlockDate: nil)
            } else {
                let newProgress = min(99, Int(progress * 100))
                let scanned = snapshot.scannedHeight
                let newRemaining = scanned > 0 && lastBlockHeight > scanned
                    ? max(1, Int(Float(lastBlockHeight - scanned) * (1 - progress)))
                    : nil
                state = .syncing(progress: newProgress, remaining: newRemaining, lastBlockDate: nil)
            }
        case let .error(error):
            if case .synchronizerDisconnected = error as? ZcashError {
                // The server cannot be reached and the engine keeps retrying. From SDK 9.0.0 a synced
                // wallet reports this on the second failed attempt, where it used to stay syncing or
                // up to date: it is a wait, not a failure. A sync that keeps failing ends as
                // rustSlipstreamSyncFailed, which is an error below. The send gate stays shut.
                state = started ? .syncing(progress: nil, remaining: nil, lastBlockDate: nil) : .idle
            } else {
                state = .notSynced(error: AppError.unknownError)
            }
        }

        // terminal stall outranks repeated syncing/error snapshots
        switch snapshot.syncStatus {
        case .syncing, .error:
            if stallTerminal {
                state = .notSynced(error: ZcashAppError(reason: .syncStalled))
            }
        default:
            break
        }

        // The SDK is not willing to state a spendable value: under the stale-tip mask, and during
        // recovery (recent-first restore), where the balance is provisional and the "spendable"
        // field carries the whole reconciled total. Progress numbers stay; only a synced tip turns
        // into "syncing without numbers" so the UI never says synced while the send gate is shut.
        if snapshot.isSpendableMasked || snapshot.isRecovering {
            spendable = false
            if case .synced = state {
                state = .syncing(progress: nil, remaining: nil, lastBlockDate: nil)
            }
        }

        return Mapped(state: state, effectiveSpendable: spendable)
    }
}
