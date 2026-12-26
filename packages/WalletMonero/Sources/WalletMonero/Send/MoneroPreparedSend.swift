import Foundation
import MoneroKit
import WalletCore

/// What a Monero send is built from. Two equal requests ask for the same transaction.
struct MoneroSendRequest: Equatable {
    let address: String
    let amount: MoneroSendAmount
    let priority: MoneroKit.SendPriority
    let memo: String?
    /// The outputs the user picked, nil when the wallet picks them.
    let selectedKeyImages: [String]?
}

/// The adapter and the wallet a transaction was prepared by. A prepared transaction lives in the kit of one adapter:
/// only that adapter can broadcast it.
struct MoneroPreparedSendOwner: Equatable {
    let adapterId: UUID
    let accountId: String
}

/// A transaction the kit has built and signed and not sent yet, with the numbers the confirmation shows.
struct MoneroPreparedTransaction: Equatable {
    let id: UUID
    /// What the recipient gets, in piconero. For a send of everything the fee is already taken out.
    let amount: UInt64
    /// The fee the broadcast pays, in piconero.
    let fee: UInt64
    let transactionCount: Int
    let isSweep: Bool
    let owner: MoneroPreparedSendOwner
    /// The kit's handle, nil only in tests.
    let handle: MoneroKit.PreparedSend?

    init(id: UUID, amount: UInt64, fee: UInt64, transactionCount: Int, isSweep: Bool, owner: MoneroPreparedSendOwner, handle: MoneroKit.PreparedSend? = nil) {
        self.id = id
        self.amount = amount
        self.fee = fee
        self.transactionCount = transactionCount
        self.isSweep = isSweep
        self.owner = owner
        self.handle = handle
    }

    init(handle: MoneroKit.PreparedSend, owner: MoneroPreparedSendOwner) {
        self.init(
            id: handle.id, amount: handle.amount, fee: handle.fee, transactionCount: handle.transactionCount, isSweep: handle.isSweep,
            owner: owner, handle: handle
        )
    }

    /// The kit's handle, for the adapter that prepared the transaction only: the kit of another adapter, or of
    /// another wallet, does not know it.
    func handle(for owner: MoneroPreparedSendOwner) throws -> MoneroKit.PreparedSend {
        try checkOwner(owner)

        guard let handle else {
            throw MoneroPreparedSendOwnerMismatch()
        }

        return handle
    }

    /// Refuses an adapter that did not prepare the transaction: another adapter of the same wallet, or another wallet.
    func checkOwner(_ owner: MoneroPreparedSendOwner) throws {
        guard self.owner == owner else {
            throw MoneroPreparedSendOwnerMismatch()
        }
    }
}

/// The wallet side of a prepared send: `MoneroAdapter`, or a stand-in in tests. All three calls can wait seconds for
/// the wallet and the node, so none is made on the main thread.
protocol MoneroPreparedSendBackend: AnyObject {
    var preparedSendOwner: MoneroPreparedSendOwner { get }
    func prepare(_ request: MoneroSendRequest) throws -> MoneroPreparedTransaction
    func commit(_ prepared: MoneroPreparedTransaction) throws -> [String]
    func discard(_ prepared: MoneroPreparedTransaction)
}

/// Thrown by an adapter asked to broadcast or free a transaction another adapter, or another wallet, prepared. Nothing
/// was sent by that call.
struct MoneroPreparedSendOwnerMismatch: Error {}

/// The decisions of a prepared send, kept apart from the wallet so that they can be tested.
enum MoneroPreparedSendRules {
    /// What a failed broadcast of a prepared transaction leaves to do. The kit's contract (`Kit.commit`):
    enum FailureAction: Equatable {
        /// Certainly not sent, and the prepared transaction is gone: build a new one and show its numbers. The user
        /// confirms again; new numbers are never sent by themselves.
        case prepareAgain
        /// Certainly not sent, and the prepared transaction is kept: the same one can be broadcast again.
        case retrySameTransaction
        /// A payment may exist: the transaction list is checked before anything is built again.
        case checkTransactions
    }

    static func failureAction(_ error: Error) -> FailureAction {
        if error is MoneroPreparedSendOwnerMismatch {
            return .prepareAgain
        }

        guard let error = error as? MoneroKit.PreparedSendError else {
            // `MoneroCoreError.transactionCommitFailed`, and anything the contract does not name: not known to be
            // unsent.
            return .checkTransactions
        }

        switch error {
        case .superseded, .discarded, .walletClosed, .expired, .fundsChanged, .chainReorganized: return .prepareAgain
        case .nodeUnreachable: return .retrySameTransaction
        case .inputsAlreadySpent, .rejectedByNode, .outcomeUnknown: return .checkTransactions
        }
    }

    /// Whether the slide is offered while the screen still shows the fee estimate. For an exact amount it is: the
    /// recipient gets that amount whatever the fee turns out to be. Not for a send of everything, whose amount is the
    /// balance minus the real fee.
    static func canConfirmOnEstimate(amount: MoneroSendAmount) -> Bool {
        switch amount {
        case .value: return true
        case .all: return false
        }
    }

    /// Whether the confirmation offers the slide.
    static func canSend(amount: MoneroSendAmount, isBuilt: Bool, hasEstimate: Bool, hasError: Bool) -> Bool {
        guard !hasError else {
            return false
        }

        return isBuilt || (hasEstimate && canConfirmOnEstimate(amount: amount))
    }

    /// Refuses an exact amount that is the whole balance or more: no fee fits beside it. An amount closer to the
    /// balance than its fee is left to the build, which knows the fee: the estimate is not a lower bound of it (the
    /// wallet prices it with a default fee rate when the node does not answer, and for a transaction a few bytes
    /// larger than a real one of one input). Not checked with selected outputs, whose sum is not known here.
    static func checkFunds(request: MoneroSendRequest, available: Decimal) throws {
        guard case let .value(amount) = request.amount, request.selectedKeyImages == nil else {
            return
        }

        if amount >= available {
            throw MoneroKit.MoneroCoreError.insufficientFunds(available.description)
        }
    }

    /// Whether a failed fee estimate says that the send is impossible, or was called off. Every other failure says
    /// nothing about the send: the wallet reports a leftover error of an earlier call (a refresh that failed a moment
    /// ago) as the failure of the estimate, and the build, which clears it, decides.
    static func isFinalEstimateError(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if case MoneroKit.MoneroCoreError.insufficientFunds = error {
            return true
        }
        return false
    }

    /// The error a flow gets for a broadcast that may have reached the network: the one the failure converts to when
    /// that is a `MaybeSentError`, and a plain one for a failure the kit's contract does not name, which is not known
    /// to be unsent either.
    static func maybeSentError(_ error: Error) -> Error {
        let converted = error.convertedError

        return converted is MaybeSentError ? converted : MoneroTransactionMaybeSentError()
    }

    enum CommitTarget: Equatable {
        case commit(MoneroPreparedTransaction)
        /// What the session holds is not what the screen shows: nothing is sent, and the screen loads again.
        case showUpdated
    }

    /// Which transaction a slide broadcasts. `shown` is the one the confirmation displayed, `current` the one the
    /// session holds now, nil when it holds none (its build failed, or another build is running).
    ///
    /// They differ when a refresh has rebuilt the transaction and the slide came before the screen showed the new one.
    /// The rebuilt one is sent without another slide, also with another fee or split into another number of
    /// transactions, as a send that is built on the slide would be. What the recipient gets must be what was shown: a
    /// rebuild for another request, with another amount, or one that became or stopped being a send of everything is
    /// not sent. A send of everything whose fee changed has another amount, so it is shown first.
    static func commitTarget(
        shown: MoneroPreparedTransaction, shownRequest: MoneroSendRequest,
        current: MoneroPreparedTransaction?, currentRequest: MoneroSendRequest?
    ) -> CommitTarget {
        guard let current, let currentRequest, currentRequest == shownRequest else {
            return .showUpdated
        }

        if current.id == shown.id {
            return .commit(current)
        }

        return current.amount == shown.amount && current.isSweep == shown.isSweep ? .commit(current) : .showUpdated
    }
}

/// The prepared transaction of one open confirmation screen.
///
/// A request that is new to the session gets the wallet's fee estimate and is armed (`snapshot`): nothing is built
/// yet. The screen that keeps the confirmation open then asks how soon to load again (`reloadInterval`), which starts
/// the build of the armed request and answers "at once" while a build runs or its result has not been handed out: the
/// next load waits for the build and returns the built transaction. A later load of the same request, the screen's
/// periodic refresh, builds again and waits for it, while the screen keeps what it shows. Each build replaces the
/// transaction built before, in the kit as well, which keeps one.
///
/// A caller that only takes one snapshot and never asks for the interval (a flow that previews a deposit to a stand-in
/// address, and builds a new confirmation for the real one) builds nothing, until it sends.
///
/// A slide broadcasts the transaction the screen showed (`commit`), or, when the screen still showed the estimate, the
/// one being built (`commitBuilt`), which it starts if nothing started it. `close` frees whatever is left.
final class MoneroPreparedSendSession {
    static let refreshInterval = 60

    enum Loaded {
        /// The session has nothing for this request.
        case nothing
        case ready(MoneroPreparedTransaction)
        case failed(Error)
    }

    /// What the confirmation shows for a request.
    struct Snapshot {
        /// The built transaction, nil while there is none.
        var prepared: MoneroPreparedTransaction?
        /// The wallet's fee estimate of a request that is not built yet.
        var estimatedFee: Decimal?
        var error: Error?
        /// Why there is no fee estimate, when the request was armed without one. It is the error to show only as long
        /// as nothing builds the request (`isDeferred`).
        var estimateError: Error?
    }

    private struct Ready {
        let prepared: MoneroPreparedTransaction
        let backend: MoneroPreparedSendBackend
    }

    private enum Outcome {
        case ready(Ready)
        case failed(Error)

        var ready: Ready? {
            if case let .ready(ready) = self {
                return ready
            }
            return nil
        }

        var loaded: Loaded {
            switch self {
            case let .ready(ready): return .ready(ready.prepared)
            case let .failed(error): return .failed(error)
            }
        }
    }

    private enum Step {
        case done(Loaded)
        case wait(Task<Void, Never>)
    }

    private enum CommitStep {
        case wait(Task<Void, Never>)
        case broadcast(Ready)
        /// Nothing is sent: the screen loads again, and the slide ends with this error.
        case refuse(Error)
    }

    /// Looked up for every build: a node switch replaces the adapter.
    private let backendProvider: () -> MoneroPreparedSendBackend
    private let openTimeout: TimeInterval
    private let openInterval: TimeInterval

    /// Called, on any thread, when a slide sent nothing and the screen has to load again: the transaction it showed
    /// is gone or changed, or the one it waited for could not be built. Set before the first load.
    var onRefreshNeeded: (() -> Void)?

    /// Called when a load or a slide is about to wait for a running build. For tests, which order their steps by it.
    var onWaitForBuild: (() -> Void)?

    private let lock = NSLock()
    /// Held by a build from its check that nothing has replaced it until the kit has prepared its transaction: the kit
    /// keeps one, the last prepared, which must be the one of the newest build. Never taken with `lock` held.
    private let buildLock = NSLock()
    private var result: (request: MoneroSendRequest, outcome: Outcome)?
    /// Whether `result` was handed to a load.
    private var delivered = false
    /// Set by a slide that found `result` to be something else than the screen shows: the next load hands it out,
    /// whether or not a load that the screen has dropped since got it before.
    private var redeliver = false
    /// Set by a slide that did not reach the node: the transaction is kept for the next slide, and the next load
    /// hands it out again in place of a rebuild, which would end it and meet the same node.
    private var keepOnce = false
    /// The request whose result the screen has shown.
    private var shownRequest: MoneroSendRequest?
    /// The request whose estimate was handed out and whose build has not started.
    private var armed: MoneroSendRequest?
    private var building: (generation: Int, request: MoneroSendRequest, task: Task<Void, Never>)?
    private var generation = 0
    private var committing = false
    private var sent = false
    private var closed = false
    /// Set by a broadcast with an unclear outcome: nothing is built or sent from this screen after it.
    private var endedError: Error?

    init(
        openTimeout: TimeInterval = MoneroWalletOpenWait.timeout, openInterval: TimeInterval = MoneroWalletOpenWait.interval,
        backendProvider: @escaping () -> MoneroPreparedSendBackend
    ) {
        self.backendProvider = backendProvider
        self.openTimeout = openTimeout
        self.openInterval = openInterval
    }

    /// What the confirmation shows for the request now. For a request that is new to the session that is the fee
    /// estimate, asked from `estimate`; the request is then armed. An estimate that fails because the send is
    /// impossible is the snapshot's error, and nothing is armed. One that fails for any other reason
    /// (`MoneroPreparedSendRules.isFinalEstimateError`) arms the request all the same, and the snapshot has neither a
    /// fee nor an error, only the reason the estimate is missing (`estimateError`): the build decides, and until it
    /// has there is nothing to confirm. A caller that never has it built shows that reason. For any other request the
    /// snapshot is the built transaction or the error of its build (`load`).
    ///
    /// The estimate comes before any build: both wait for the same queue of the kit, which a build holds for seconds.
    /// A load the screen has cancelled starts nothing.
    func snapshot(request: MoneroSendRequest, estimate: () async throws -> Decimal) async -> Snapshot {
        if isNew(request: request) {
            var fee: Decimal?
            var estimateError: Error?

            do {
                fee = try await estimate()
            } catch {
                if MoneroPreparedSendRules.isFinalEstimateError(error) {
                    return Snapshot(error: error)
                }
                estimateError = error
            }

            guard !Task.isCancelled else {
                return Snapshot(error: CancellationError())
            }

            arm(request: request)
            return Snapshot(estimatedFee: fee, estimateError: estimateError)
        }

        guard !Task.isCancelled else {
            return Snapshot(error: CancellationError())
        }

        switch await load(request: request) {
        case let .ready(prepared): return Snapshot(prepared: prepared)
        case let .failed(error): return Snapshot(error: error)
        case .nothing: return Snapshot()
        }
    }

    /// Whether the session has nothing for this request yet: neither an estimate handed out, a build nor a result,
    /// and the screen has not shown one.
    func isNew(request: MoneroSendRequest) -> Bool {
        lock.withLock { _isNew(request: request) }
    }

    /// Notes that the estimate of a new request is on its way to the screen. The build starts with
    /// `reloadInterval`, with the next `load`, or with the slide.
    func arm(request: MoneroSendRequest) {
        lock.withLock {
            if _isNew(request: request) {
                armed = request
            }
        }
    }

    /// Whether the request is armed and nothing has started its build: its snapshot went to a caller that has not
    /// asked for the next load. A screen asks as soon as it has the snapshot; a flow that only previews never does,
    /// and no build will tell it what the estimate could not.
    func isDeferred(request: MoneroSendRequest) -> Bool {
        lock.withLock { armed == request }
    }

    /// In how many seconds the screen that shows the last snapshot loads again. Asking starts the build of the armed
    /// request. No time while a build runs, or its result waits to be handed out: that load waits for the build and
    /// brings its fee and amount. After that, the time between two builds: the kit refuses a transaction older than
    /// ten minutes, and each build takes the fee and the outputs as they are now.
    var reloadInterval: Int {
        lock.withLock {
            guard !closed, endedError == nil, !committing, !sent else {
                return Self.refreshInterval
            }

            if let armed {
                _ = startBuild(request: armed)
            }

            return building != nil || (result != nil && (!delivered || redeliver)) ? 0 : Self.refreshInterval
        }
    }

    /// The built transaction of the request. Waits for the build that is running, starts the build of an armed
    /// request and waits for it; with none running and the result already handed out, builds again and waits for
    /// that.
    func load(request: MoneroSendRequest) async -> Loaded {
        let step = lock.withLock { () -> Step in
            if let endedError {
                return .done(.failed(endedError))
            }
            if closed {
                return .done(.failed(CancellationError()))
            }
            // A broadcast is running, or done: what is held stays as it is.
            if committing || sent {
                return .done(heldResult(for: request))
            }

            if let building, building.request == request {
                return .wait(building.task)
            }

            if building == nil, let result, result.request == request {
                if keepOnce {
                    keepOnce = false
                    return .done(deliver(result.outcome, request: request))
                }
                if !delivered || redeliver {
                    redeliver = false
                    return .done(deliver(result.outcome, request: request))
                }
            }

            // A new build: of an armed request, the refresh of a shown one, or a changed one.
            return .wait(startBuild(request: request))
        }

        switch step {
        case let .done(loaded):
            return loaded
        case let .wait(task):
            onWaitForBuild?()
            await task.value

            return lock.withLock {
                guard !closed, building == nil, let result, result.request == request else {
                    return .nothing
                }

                // `redeliver` stays as it is: a slide may have set it while this load waited, and the screen drops
                // the load of a sync that a slide cancelled.
                return deliver(result.outcome, request: request)
            }
        }
    }

    /// Broadcasts the transaction the screen showed and returns its hashes. Throws:
    /// - `MoneroPreparedSendError.outdated`: nothing was sent, and the screen was asked to load the new transaction;
    /// - `MoneroPreparedSendError.nodeUnreachable`: nothing was sent, the same call can be made again;
    /// - `MoneroPreparedSendError.sendInProgress`: another slide of this screen is being sent;
    /// - `CancellationError`: the screen was closed, nothing was sent;
    /// - a `MaybeSentError`: the transaction list has to be checked; no later call builds or sends anything.
    func commit(shown: MoneroPreparedTransaction, request: MoneroSendRequest) async throws -> [String] {
        try await commit { [self] in
            // A refresh that is building has already replaced the shown transaction in the kit: its result decides.
            if let building {
                return .wait(building.task)
            }

            let current = result?.request == request ? result?.outcome.ready : nil

            switch MoneroPreparedSendRules.commitTarget(
                shown: shown, shownRequest: request, current: current?.prepared, currentRequest: current.map { _ in request }
            ) {
            case .commit:
                guard let current else {
                    return .refuse(MoneroPreparedSendError.outdated)
                }
                return .broadcast(current)
            case .showUpdated:
                // what is held was not shown yet: the next load hands it out without another build
                redeliver = true
                return .refuse(MoneroPreparedSendError.outdated)
            }
        }
    }

    /// The slide of a screen that still showed the fee estimate: waits for the build of that request, which it starts
    /// if nothing has, and broadcasts its transaction, whatever its fee turned out to be. The amount is the one shown:
    /// only a send of an exact amount can be confirmed on an estimate. Throws what `commit` throws, and the error of
    /// a build that failed: nothing was sent, and the screen was asked to load again and show it.
    func commitBuilt(request: MoneroSendRequest) async throws -> [String] {
        try await commit { [self] in
            if let building {
                return .wait(building.task)
            }

            guard let result, result.request == request else {
                guard armed == request else {
                    return .refuse(MoneroPreparedSendError.outdated)
                }
                return .wait(startBuild(request: request))
            }

            switch result.outcome {
            case let .ready(ready):
                return .broadcast(ready)
            case let .failed(error):
                redeliver = true
                return .refuse(error)
            }
        }
    }

    /// The screen is gone: the prepared transaction is freed, and so is the one a running build still returns. A
    /// slide that waits for that build sends nothing. A broadcast that has begun is not touched: it ends as it would
    /// with the screen open, and its outcome is reported; a transaction it leaves unsent in the kit is freed when it
    /// ends (`broadcast`).
    func close() {
        let ready = lock.withLock { () -> Ready? in
            closed = true
            armed = nil
            let ready = sent || committing ? nil : result?.outcome.ready
            result = nil
            return ready
        }

        if let ready {
            ready.backend.discard(ready.prepared)
        }
    }

    // MARK: - Called with the lock held

    private func _isNew(request: MoneroSendRequest) -> Bool {
        guard !closed, endedError == nil, !committing, !sent else {
            return false
        }

        return armed != request && building?.request != request && result?.request != request && shownRequest != request
    }

    private func heldResult(for request: MoneroSendRequest) -> Loaded {
        guard let result, result.request == request else {
            return .nothing
        }

        return result.outcome.loaded
    }

    private func deliver(_ outcome: Outcome, request: MoneroSendRequest) -> Loaded {
        delivered = true
        shownRequest = request

        return outcome.loaded
    }

    private func startBuild(request: MoneroSendRequest) -> Task<Void, Never> {
        generation += 1
        armed = nil
        keepOnce = false

        let generation = generation
        let provider = backendProvider
        let timeout = openTimeout
        let interval = openInterval

        let task = Task.detached { [weak self] in
            var outcome: Outcome

            do {
                outcome = try await .ready(MoneroWalletOpenWait.run(timeout: timeout, interval: interval) { [weak self] in
                    guard let self else {
                        throw CancellationError()
                    }

                    // One build at a time checks and prepares: a build that was replaced after its check would
                    // otherwise prepare after the newer one, and end that one's transaction in the kit. The newer
                    // build waits here no longer than it would wait for the kit, which prepares one at a time.
                    return try buildLock.withLock {
                        // The backend is looked up on every try: the one of a wallet that never opens is a replaced
                        // adapter.
                        let backend = provider()

                        // Checked before every try: a build nobody waits for any more must not reach the kit, where
                        // it would end the transaction of the screen that replaced this one.
                        guard self.isCurrent(generation: generation) else {
                            throw CancellationError()
                        }

                        return try Ready(prepared: backend.prepare(request), backend: backend)
                    }
                })
            } catch {
                outcome = .failed(error)
            }

            // An exact amount that the kit could only send as everything there is (the amount is the sum of the
            // selected outputs): the recipient would get less than the amount, by the fee. It is not sent.
            if let ready = outcome.ready, ready.prepared.isSweep, MoneroPreparedSendRules.canConfirmOnEstimate(amount: request.amount) {
                ready.backend.discard(ready.prepared)
                outcome = .failed(MoneroWalletError.invalidAmount)
            }

            if let self {
                finishBuild(generation: generation, request: request, outcome: outcome)
            } else if let ready = outcome.ready {
                ready.backend.discard(ready.prepared)
            }
        }

        building = (generation, request, task)

        return task
    }

    // MARK: -

    private func isCurrent(generation: Int) -> Bool {
        lock.withLock { !closed && endedError == nil && building?.generation == generation }
    }

    /// Runs `decide` with the lock held until it has an answer that is not "wait for this build": a build that started
    /// between the wait and the decision is waited for as well.
    private func commit(decide: () -> CommitStep) async throws -> [String] {
        while true {
            let step = try lock.withLock { () -> CommitStep in
                if let endedError {
                    throw endedError
                }
                if closed {
                    throw CancellationError()
                }
                // not "nothing was sent": the other slide may be sending
                if committing {
                    throw MoneroPreparedSendError.sendInProgress
                }

                let step = decide()

                if case .broadcast = step {
                    committing = true
                }

                return step
            }

            switch step {
            case let .wait(task):
                onWaitForBuild?()
                await task.value
            case let .broadcast(target):
                return try broadcast(target)
            case let .refuse(error):
                onRefreshNeeded?()
                throw error
            }
        }
    }

    /// Called with `committing` set. The kit's call blocks until the node has answered.
    private func broadcast(_ target: Ready) throws -> [String] {
        do {
            let hashes = try target.backend.commit(target.prepared)

            lock.withLock {
                sent = true
                committing = false
            }

            return hashes
        } catch {
            switch MoneroPreparedSendRules.failureAction(error) {
            case .prepareAgain:
                lock.withLock {
                    result = nil
                    delivered = false
                    redeliver = false
                    // the fee is estimated and the transaction built as for a screen just opened
                    shownRequest = nil
                    committing = false
                }
                target.backend.discard(target.prepared)
                onRefreshNeeded?()

                throw MoneroPreparedSendError.outdated

            case .retrySameTransaction:
                let closed = lock.withLock { () -> Bool in
                    keepOnce = true
                    committing = false
                    return self.closed
                }

                // The kit keeps the transaction for another try. A screen that closed during the broadcast makes
                // none, and `close` left the transaction alone while it was being sent: it is freed here.
                if closed {
                    target.backend.discard(target.prepared)
                }

                throw MoneroPreparedSendError.nodeUnreachable

            case .checkTransactions:
                let shownError = MoneroPreparedSendRules.maybeSentError(error)

                lock.withLock {
                    endedError = shownError
                    committing = false
                }

                throw shownError
            }
        }
    }

    private func finishBuild(generation: Int, request: MoneroSendRequest, outcome: Outcome) {
        var unused = [Ready]()

        lock.withLock {
            guard !closed, endedError == nil, building?.generation == generation else {
                // replaced by a newer build, or nobody is left to send it
                if let ready = outcome.ready {
                    unused.append(ready)
                }
                return
            }

            building = nil

            // The transaction built before: the kit dropped it when this build reached it, and a build that failed
            // earlier than that leaves it to be freed here.
            if let previous = result?.outcome.ready, previous.prepared.id != outcome.ready?.prepared.id {
                unused.append(previous)
            }

            result = (request, outcome)
            delivered = false
            redeliver = false
        }

        for ready in unused {
            ready.backend.discard(ready.prepared)
        }
    }
}
