import Foundation
import MarketKit
import MoneroKit
import Testing
@testable import WalletCore
@testable import WalletMonero

/// Closed while a call has to stay unfinished.
private final class Gate {
    private let condition = NSCondition()
    private var closed = false

    func close() {
        condition.withLock { closed = true }
    }

    func open() {
        condition.withLock {
            closed = false
            condition.broadcast()
        }
    }

    func pass() {
        condition.withLock {
            while closed {
                condition.wait()
            }
        }
    }
}

/// A clock for `MoneroEstimateRetry` that moves only when the retry waits.
private final class FakeClock {
    private(set) var now: TimeInterval = 100
    private(set) var sleeps = [TimeInterval]()

    func sleep(_ seconds: TimeInterval) {
        sleeps.append(seconds)
        now += seconds
    }
}

private final class Counter {
    private let lock = NSLock()
    private var _value = 0

    var value: Int {
        lock.withLock { _value }
    }

    func increment() {
        lock.withLock { _value += 1 }
    }
}

private final class FakeBackend: MoneroPreparedSendBackend {
    let preparedSendOwner: MoneroPreparedSendOwner

    private let lock = NSLock()
    private var fees: [UInt64]
    private var amounts: [UInt64]
    private let sweeps: Bool
    private var prepareErrors: [Error?]
    private var commitErrors: [Error?]
    private var _prepared = [MoneroPreparedTransaction]()
    private var _requests = [MoneroSendRequest]()
    private var _committed = [UUID]()
    private var _discarded = [UUID]()

    /// Passed by a build before it prepares, and by a broadcast before it commits.
    let gate = Gate()
    let commitGate = Gate()
    /// Counts the builds and the broadcasts that have reached their gate.
    let prepareCalls = Counter()
    let commitCalls = Counter()

    init(accountId: String = "account", fees: [UInt64] = [], amounts: [UInt64] = [], sweeps: Bool = false, prepareErrors: [Error?] = [], commitErrors: [Error?] = []) {
        preparedSendOwner = MoneroPreparedSendOwner(adapterId: UUID(), accountId: accountId)
        self.fees = fees
        self.amounts = amounts
        self.sweeps = sweeps
        self.prepareErrors = prepareErrors
        self.commitErrors = commitErrors
    }

    var prepared: [MoneroPreparedTransaction] {
        lock.withLock { _prepared }
    }

    var requests: [MoneroSendRequest] {
        lock.withLock { _requests }
    }

    var committed: [UUID] {
        lock.withLock { _committed }
    }

    var discarded: [UUID] {
        lock.withLock { _discarded }
    }

    func prepare(_ request: MoneroSendRequest) throws -> MoneroPreparedTransaction {
        prepareCalls.increment()
        gate.pass()

        return try lock.withLock {
            if !prepareErrors.isEmpty, let error = prepareErrors.removeFirst() {
                throw error
            }

            let fee = fees.isEmpty ? 30 : fees.removeFirst()
            let amount = amounts.isEmpty ? 1000 : amounts.removeFirst()
            let transaction = MoneroPreparedTransaction(id: UUID(), amount: amount, fee: fee, transactionCount: 1, isSweep: sweeps, owner: preparedSendOwner)
            _prepared.append(transaction)
            _requests.append(request)
            return transaction
        }
    }

    func commit(_ prepared: MoneroPreparedTransaction) throws -> [String] {
        commitCalls.increment()
        commitGate.pass()

        return try lock.withLock {
            // the check of `MoneroAdapter.commit`
            try prepared.checkOwner(preparedSendOwner)

            if !commitErrors.isEmpty, let error = commitErrors.removeFirst() {
                throw error
            }

            _committed.append(prepared.id)
            return ["hash"]
        }
    }

    func discard(_ prepared: MoneroPreparedTransaction) {
        lock.withLock { _discarded.append(prepared.id) }
    }
}

struct MoneroPreparedSendTests {
    private static func request(priority: SendPriority = .default, amount: MoneroSendAmount = .value(1), selected: [String]? = nil) -> MoneroSendRequest {
        MoneroSendRequest(address: "address", amount: amount, priority: priority, memo: nil, selectedKeyImages: selected)
    }

    private static func transaction(amount: UInt64 = 1000, fee: UInt64 = 30, count: Int = 1, isSweep: Bool = false, accountId: String = "account") -> MoneroPreparedTransaction {
        MoneroPreparedTransaction(
            id: UUID(), amount: amount, fee: fee, transactionCount: count, isSweep: isSweep,
            owner: MoneroPreparedSendOwner(adapterId: UUID(), accountId: accountId)
        )
    }

    /// `waits` counts the loads and slides that have begun to wait for a build.
    private static func session(_ backend: FakeBackend, refreshes: Counter = Counter(), waits: Counter = Counter()) -> MoneroPreparedSendSession {
        let session = MoneroPreparedSendSession(openTimeout: 0.2, openInterval: 0.05) { backend }
        session.onRefreshNeeded = { refreshes.increment() }
        session.onWaitForBuild = { waits.increment() }
        return session
    }

    /// Waits until the other tasks have reached the point the condition describes.
    private static func until(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 1000 where !condition() {
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        guard condition() else {
            throw TestError.timeout
        }
    }

    /// What the confirmation does on a load: the snapshot, with a fee estimate of 0.01.
    private static func snapshot(_ session: MoneroPreparedSendSession, request: MoneroSendRequest = request(), estimates: Counter = Counter()) async -> MoneroPreparedSendSession.Snapshot {
        await session.snapshot(request: request) {
            estimates.increment()
            return Decimal(string: "0.01")!
        }
    }

    /// Opens the screen: the estimate, then the screen asks for the interval, which starts the build, and loads
    /// again, which brings the built transaction.
    private static func open(_ session: MoneroPreparedSendSession, request: MoneroSendRequest = request()) async throws -> MoneroPreparedTransaction {
        let first = await snapshot(session, request: request)
        guard first.prepared == nil, first.error == nil, first.estimatedFee != nil, session.reloadInterval == 0 else {
            throw TestError.unexpected
        }

        guard let transaction = await snapshot(session, request: request).prepared, session.reloadInterval == MoneroPreparedSendSession.refreshInterval else {
            throw TestError.unexpected
        }
        return transaction
    }

    private enum TestError: Error {
        case unexpected
        case timeout
    }

    private static let coinRate: Decimal = 1_000_000_000_000

    private static let token = Token(
        coin: Coin(uid: "monero", name: "Monero", code: "XMR"),
        blockchain: Blockchain(type: .monero, name: "Monero", explorerUrl: nil),
        type: .native,
        decimals: 12
    )

    // MARK: - Failure classes

    @Test func certainlyUnsentErrorsWithoutTheTransactionLeadToANewBuild() {
        for error in [PreparedSendError.superseded, .discarded, .walletClosed, .expired, .fundsChanged, .chainReorganized] {
            #expect(MoneroPreparedSendRules.failureAction(error) == .prepareAgain)
            #expect(error.convertedError as? MoneroPreparedSendError == .outdated)
            #expect(!error.isMaybeSent)
        }
    }

    @Test func unreachableNodeKeepsTheTransactionForAnotherTry() {
        #expect(MoneroPreparedSendRules.failureAction(PreparedSendError.nodeUnreachable) == .retrySameTransaction)
        #expect(PreparedSendError.nodeUnreachable.convertedError as? MoneroPreparedSendError == .nodeUnreachable)
        #expect(!PreparedSendError.nodeUnreachable.isMaybeSent)
    }

    @Test func unclearOutcomesSendTheUserToTheTransactionList() {
        for error in [PreparedSendError.inputsAlreadySpent, .rejectedByNode, .outcomeUnknown] {
            #expect(MoneroPreparedSendRules.failureAction(error) == .checkTransactions)
            #expect(error.convertedError is MoneroTransactionMaybeSentError)
            #expect(error.isMaybeSent)
        }

        let commitFailed = MoneroCoreError.transactionCommitFailed("x")
        #expect(MoneroPreparedSendRules.failureAction(commitFailed) == .checkTransactions)
        #expect(commitFailed.convertedError is MoneroTransactionMaybeSentError)
        #expect(commitFailed.isMaybeSent)

        // an error the contract does not name is not taken for "not sent"
        #expect(MoneroPreparedSendRules.failureAction(TestError.unexpected) == .checkTransactions)
    }

    @Test func aTransactionOfAnotherAdapterWasNotSent() {
        #expect(MoneroPreparedSendRules.failureAction(MoneroPreparedSendOwnerMismatch()) == .prepareAgain)
    }

    // MARK: - When the slide is offered

    @Test func theSlideIsOfferedOnTheEstimateForAnExactAmountOnly() {
        #expect(MoneroPreparedSendRules.canConfirmOnEstimate(amount: .value(1)))
        #expect(!MoneroPreparedSendRules.canConfirmOnEstimate(amount: .all(1)))

        // an exact amount: on its estimate, and once built
        #expect(MoneroPreparedSendRules.canSend(amount: .value(1), isBuilt: false, hasEstimate: true, hasError: false))
        #expect(MoneroPreparedSendRules.canSend(amount: .value(1), isBuilt: true, hasEstimate: false, hasError: false))
        // not with no fee to show
        #expect(!MoneroPreparedSendRules.canSend(amount: .value(1), isBuilt: false, hasEstimate: false, hasError: false))

        // everything: only once built
        #expect(!MoneroPreparedSendRules.canSend(amount: .all(1), isBuilt: false, hasEstimate: true, hasError: false))
        #expect(MoneroPreparedSendRules.canSend(amount: .all(1), isBuilt: true, hasEstimate: false, hasError: false))

        // never with an error
        #expect(!MoneroPreparedSendRules.canSend(amount: .value(1), isBuilt: true, hasEstimate: true, hasError: true))
    }

    @Test func anExactAmountOfTheWholeBalanceOrMoreIsRefusedAndACloserCallIsLeftToTheBuild() throws {
        #expect(throws: MoneroCoreError.self) {
            try MoneroPreparedSendRules.checkFunds(request: Self.request(amount: .value(1)), available: 1)
        }
        #expect(throws: MoneroCoreError.self) {
            try MoneroPreparedSendRules.checkFunds(request: Self.request(amount: .value(2)), available: 1)
        }

        // just below the balance: the estimate does not decide whether the fee fits
        try MoneroPreparedSendRules.checkFunds(request: Self.request(amount: .value(Decimal(string: "0.999999999999")!)), available: 1)

        // a send of everything takes its fee out of the amount, and a selection's sum is not the balance
        try MoneroPreparedSendRules.checkFunds(request: Self.request(amount: .all(1)), available: 1)
        try MoneroPreparedSendRules.checkFunds(request: Self.request(amount: .value(1), selected: ["k"]), available: 1)
    }

    @Test func onlyAnEstimateThatSaysTheSendIsImpossibleIsFinal() {
        #expect(MoneroPreparedSendRules.isFinalEstimateError(MoneroCoreError.insufficientFunds("1")))
        #expect(MoneroPreparedSendRules.isFinalEstimateError(CancellationError()))
        #expect(!MoneroPreparedSendRules.isFinalEstimateError(MoneroCoreError.transactionEstimationFailed("x")))
        #expect(!MoneroPreparedSendRules.isFinalEstimateError(MoneroWalletNotOpenError.notSynced))

        // asked again: the leftover error of another call; not a wallet the open wait has given up on
        #expect(MoneroEstimateRetry.isRetryable(MoneroCoreError.transactionEstimationFailed("x")))
        // nor an error that asking again cannot change
        #expect(!MoneroEstimateRetry.isRetryable(MoneroWalletError.invalidAmount))
        #expect(!MoneroEstimateRetry.isRetryable(MoneroCoreError.walletStatusError("x")))
        #expect(!MoneroEstimateRetry.isRetryable(MoneroCoreError.nativeException("x")))
        #expect(!MoneroEstimateRetry.isRetryable(MoneroCoreError.insufficientFunds("1")))
        #expect(!MoneroEstimateRetry.isRetryable(MoneroWalletNotOpenError.syncing))
        #expect(!MoneroEstimateRetry.isRetryable(CancellationError()))
    }

    @Test func anEstimateThatFailsForAPassingReasonIsAskedAgainAndThenShown() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)
        let attempts = Counter()
        let clock = FakeClock()

        let snapshot = await session.snapshot(request: Self.request()) {
            try await MoneroEstimateRetry.run(timeout: 2, interval: 0.5, now: { clock.now }, sleep: { clock.sleep($0) }) {
                attempts.increment()
                if attempts.value < 3 {
                    throw MoneroCoreError.transactionEstimationFailed("x")
                }
                return 7
            }
        }

        #expect(attempts.value == 3)
        #expect(clock.sleeps == [0.5, 0.5])
        #expect(snapshot.estimatedFee == 7)
        #expect(snapshot.error == nil)
        #expect(snapshot.estimateError == nil)
        #expect(session.reloadInterval == 0)
    }

    /// The tries end by the time that has passed, whatever the retry is told the time is: a try is made, and the
    /// next one only if it starts before the deadline.
    @Test func theEstimateIsAskedAgainUntilTheDeadlineOfItsOwnClock() async {
        let attempts = Counter()
        let clock = FakeClock()

        await #expect(throws: MoneroCoreError.self) {
            _ = try await MoneroEstimateRetry.run(timeout: 2, interval: 0.5, now: { clock.now }, sleep: { clock.sleep($0) }) { () -> Int in
                attempts.increment()
                throw MoneroCoreError.transactionEstimationFailed("x")
            }
        }

        // at 0, 0.5, 1, 1.5 and 2 seconds
        #expect(attempts.value == 5)
        #expect(clock.sleeps == [0.5, 0.5, 0.5, 0.5])

        // the default clock is the time since the device started, which a change of its date does not move
        let before = MoneroEstimateRetry.uptime()
        #expect(before > 0)
        #expect(MoneroEstimateRetry.uptime() >= before)
    }

    @Test func anEstimateErrorThatCannotPassIsNotAskedAgain() async {
        let attempts = Counter()
        let clock = FakeClock()

        await #expect(throws: MoneroWalletError.invalidAmount) {
            _ = try await MoneroEstimateRetry.run(timeout: 2, interval: 0.5, now: { clock.now }, sleep: { clock.sleep($0) }) { () -> Int in
                attempts.increment()
                throw MoneroWalletError.invalidAmount
            }
        }

        #expect(attempts.value == 1)
        #expect(clock.sleeps.isEmpty)
    }

    @Test func anEstimateThatKeepsFailingStillArmsAndTheBuildDecides() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)
        let attempts = Counter()
        let clock = FakeClock()

        let snapshot = await session.snapshot(request: Self.request()) {
            try await MoneroEstimateRetry.run(timeout: 2, interval: 0.5, now: { clock.now }, sleep: { clock.sleep($0) }) {
                attempts.increment()
                throw MoneroCoreError.transactionEstimationFailed("x")
            }
        }

        // neither a fee nor an error: nothing to confirm yet, and no slide with an empty fee row
        #expect(attempts.value == 5)
        #expect(snapshot.estimatedFee == nil)
        #expect(snapshot.error == nil)
        #expect(snapshot.prepared == nil)
        #expect(!MoneroPreparedSendRules.canSend(amount: .value(1), isBuilt: false, hasEstimate: false, hasError: false))

        // the confirmation data of a caller that has not had the build started shows why there is no fee
        let sendData = MoneroSendHandler.SendData(
            token: Self.token, request: Self.request(), coinRate: Self.coinRate, session: session,
            prepared: nil, transactionError: snapshot.error, estimatedFee: snapshot.estimatedFee, estimateError: snapshot.estimateError
        )
        guard case MoneroCoreError.transactionEstimationFailed? = sendData.transactionError else {
            throw TestError.unexpected
        }
        #expect(!sendData.canSend)
        #expect(sendData.sendButtonTitle == nil)

        // the screen loads again at once: from then on the build decides, and its data waits without an error
        #expect(session.reloadInterval == 0)
        #expect(sendData.transactionError == nil)
        #expect(sendData.sendButtonTitle == .send)
        let built = try #require(await Self.snapshot(session).prepared)
        #expect(backend.prepared == [built])
    }

    @Test func anEstimateThatSaysTheFundsAreShortIsNotAskedAgainAndArmsNothing() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)
        let attempts = Counter()

        let snapshot = await session.snapshot(request: Self.request()) {
            try await MoneroEstimateRetry.run(timeout: 2, interval: 0.01) {
                attempts.increment()
                throw MoneroCoreError.insufficientFunds("1")
            }
        }

        #expect(attempts.value == 1)
        guard case MoneroCoreError.insufficientFunds? = snapshot.error else {
            throw TestError.unexpected
        }
        #expect(session.isNew(request: Self.request()))
        #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
        #expect(backend.prepareCalls.value == 0)
    }

    @Test func theConfirmationDataThrowsTheErrorsOfItsSlideAsTheyAre() async throws {
        let token = Token(
            coin: Coin(uid: "monero", name: "Monero", code: "XMR"),
            blockchain: Blockchain(type: .monero, name: "Monero", explorerUrl: nil),
            type: .native,
            decimals: 12
        )

        func data(_ session: MoneroPreparedSendSession, prepared: MoneroPreparedTransaction) -> MoneroSendHandler.SendData {
            MoneroSendHandler.SendData(
                token: token, request: Self.request(), coinRate: 1_000_000_000_000, session: session,
                prepared: prepared, transactionError: nil, estimatedFee: nil
            )
        }

        // nothing was sent: an ordinary error with its text, which the screen presents as any failed send
        var backend = FakeBackend(commitErrors: [PreparedSendError.nodeUnreachable])
        var session = Self.session(backend)
        var sendData = try await data(session, prepared: Self.open(session))

        do {
            try await sendData.commit()
            Issue.record("the commit did not throw")
        } catch {
            #expect(error as? MoneroPreparedSendError == .nodeUnreachable)
            #expect(!(error is IHandledSendError))
            #expect(!error.isMaybeSent)
            // no text of its own: the screen's generic copy covers it
            #expect(!(error is LocalizedError))
        }

        // the same data sends on the next slide
        #expect(try await sendData.commit() == ["hash"])

        // may have been sent: for the screen to show in place of the confirmation
        backend = FakeBackend(commitErrors: [MoneroCoreError.transactionCommitFailed("x")])
        session = Self.session(backend)
        sendData = try await data(session, prepared: Self.open(session))

        do {
            try await sendData.commit()
            Issue.record("the commit did not throw")
        } catch {
            #expect(error is MoneroTransactionMaybeSentError)
            #expect(error.isMaybeSent)
        }
    }

    @Test func theConfirmationDataOffersTheSlideAndShowsTheFeeOfWhatItHolds() {
        let token = Token(
            coin: Coin(uid: "monero", name: "Monero", code: "XMR"),
            blockchain: Blockchain(type: .monero, name: "Monero", explorerUrl: nil),
            type: .native,
            decimals: 12
        )
        let session = Self.session(FakeBackend())
        let coinRate: Decimal = 1_000_000_000_000

        func data(amount: MoneroSendAmount, prepared: MoneroPreparedTransaction? = nil, error: Error? = nil, estimate: Decimal? = nil) -> MoneroSendHandler.SendData {
            MoneroSendHandler.SendData(
                token: token, request: Self.request(amount: amount), coinRate: coinRate, session: session,
                prepared: prepared, transactionError: error, estimatedFee: estimate
            )
        }

        let estimate = Decimal(string: "0.01")!

        let exact = data(amount: .value(1), estimate: estimate)
        #expect(exact.canSend)
        #expect(exact.sendButtonTitle == nil)
        #expect(exact.fee == estimate)

        func shownAmount(_ data: MoneroSendHandler.SendData) -> Decimal {
            data.amountData(amountToken: token, currency: Currency(code: "USD", symbol: "$", decimal: 2), amountTokenRate: nil).appValue.value
        }

        #expect(shownAmount(exact) == 1)

        // a send of everything shows what the estimated fee leaves, and no slide, since the built one may differ
        let everything = data(amount: .all(1), estimate: estimate)
        #expect(!everything.canSend)
        #expect(everything.sendButtonTitle == .send)
        #expect(shownAmount(everything) == Decimal(string: "0.99")!)

        let noFee = data(amount: .value(1))
        #expect(!noFee.canSend)
        #expect(noFee.sendButtonTitle == .send)

        let built = data(amount: .all(1), prepared: Self.transaction(amount: 980_000_000_000, fee: 20_000_000_000, isSweep: true), estimate: estimate)
        #expect(built.canSend)
        #expect(built.sendButtonTitle == nil)
        #expect(built.fee == Decimal(string: "0.02")!)
        // the amount of the built transaction, which is what the recipient gets, not the balance minus the estimate
        #expect(shownAmount(built) == Decimal(string: "0.98")!)

        let failed = data(amount: .value(1), error: MoneroCoreError.insufficientFunds("1"), estimate: estimate)
        #expect(!failed.canSend)
        #expect(failed.sendButtonTitle == nil)
    }

    // MARK: - Which transaction a slide sends

    @Test func theShownTransactionIsCommitted() {
        let shown = Self.transaction()

        #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: Self.request(), current: shown, currentRequest: Self.request()) == .commit(shown))
    }

    @Test func aRebuiltTransactionIsCommittedWithAnotherFeeButNeverWithAnotherAmount() {
        let shown = Self.transaction()
        let request = Self.request()

        for rebuilt in [Self.transaction(), Self.transaction(fee: 31), Self.transaction(count: 2), Self.transaction(fee: 90, count: 3)] {
            #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: request, current: rebuilt, currentRequest: request) == .commit(rebuilt))
        }

        for rebuilt in [Self.transaction(amount: 999), Self.transaction(amount: 1001), Self.transaction(isSweep: true)] {
            #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: request, current: rebuilt, currentRequest: request) == .showUpdated)
        }
    }

    @Test func aRebuiltSendOfEverythingIsCommittedOnlyWithTheShownAmount() {
        let shown = Self.transaction(amount: 970, fee: 30, isSweep: true)
        let request = Self.request()

        let same = Self.transaction(amount: 970, fee: 30, isSweep: true)
        #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: request, current: same, currentRequest: request) == .commit(same))

        // another fee leaves another amount
        let other = Self.transaction(amount: 960, fee: 40, isSweep: true)
        #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: request, current: other, currentRequest: request) == .showUpdated)
        #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: request, current: Self.transaction(amount: 970), currentRequest: request) == .showUpdated)
    }

    @Test func nothingIsCommittedForAnotherRequestOrWithoutATransaction() {
        let shown = Self.transaction()

        #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: Self.request(), current: shown, currentRequest: Self.request(priority: .high)) == .showUpdated)
        #expect(MoneroPreparedSendRules.commitTarget(shown: shown, shownRequest: Self.request(), current: nil, currentRequest: nil) == .showUpdated)
    }

    // MARK: - Session: estimate, build, reload

    @Test func theFirstLoadIsTheEstimateAndTheBuildStartsWhenTheScreenAsksForItsNextLoad() async throws {
        let backend = FakeBackend()
        let refreshes = Counter()
        let waits = Counter()
        let estimates = Counter()
        let session = Self.session(backend, refreshes: refreshes, waits: waits)

        backend.gate.close()
        let first = await Self.snapshot(session, estimates: estimates)
        #expect(first.estimatedFee == Decimal(string: "0.01")!)
        #expect(first.prepared == nil)
        #expect(first.error == nil)
        #expect(backend.prepareCalls.value == 0)

        // the screen asks when to load again: the build starts, and the answer is "now"
        #expect(session.reloadInterval == 0)
        try await Self.until { backend.prepareCalls.value == 1 }
        #expect(session.reloadInterval == 0)

        // that load waits for the build, without another estimate or build
        let reload = Task { await Self.snapshot(session, estimates: estimates) }
        try await Self.until { waits.value == 1 }
        #expect(backend.prepared.isEmpty)
        backend.gate.open()

        let second = await reload.value
        #expect(second.prepared == backend.prepared.first)
        #expect(second.prepared != nil)
        #expect(estimates.value == 1)
        #expect(backend.prepareCalls.value == 1)
        #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
        // the built transaction reaches the screen by its own reload, not by a refresh request
        #expect(refreshes.value == 0)
    }

    /// Private Send and Cross Pay wrap the handler: a new one for every preview, one load each, and the interval is
    /// never asked.
    @Test func aCallerThatOnlyLoadsOnceBuildsNothingUntilItSends() async throws {
        let backend = FakeBackend()

        for _ in 0 ..< 3 {
            let preview = Self.session(backend)
            let snapshot = await Self.snapshot(preview)
            #expect(snapshot.estimatedFee != nil)
            preview.close()
        }
        #expect(backend.prepareCalls.value == 0)
        #expect(backend.discarded.isEmpty)

        // the deposit: one load, then the send, which builds and broadcasts
        let deposit = Self.session(backend)
        _ = await Self.snapshot(deposit)
        #expect(backend.prepareCalls.value == 0)

        let hashes = try await deposit.commitBuilt(request: Self.request())

        #expect(hashes == ["hash"])
        #expect(backend.prepared.count == 1)
        #expect(backend.committed == [backend.prepared[0].id])
    }

    /// The handoff of those flows: the preview is confirmation data for a stand-in address, and when the order exists
    /// a new handler loads data for the order's address once and sends it. What is built and broadcast is the
    /// transaction to the order's address, for the order's amount; nothing is ever built for the stand-in.
    @Test func theDepositOfAnOrderIsBuiltForTheOrdersAddressNotThePreviewedOne() async throws {
        let backend = FakeBackend()

        func data(address: String) async -> MoneroSendHandler.SendData {
            let session = Self.session(backend)
            let request = MoneroSendRequest(address: address, amount: .value(1), priority: .default, memo: nil, selectedKeyImages: nil)
            let snapshot = await Self.snapshot(session, request: request)

            return MoneroSendHandler.SendData(
                token: Self.token, request: request, coinRate: Self.coinRate, session: session,
                prepared: snapshot.prepared, transactionError: snapshot.error, estimatedFee: snapshot.estimatedFee, estimateError: snapshot.estimateError
            )
        }

        let preview = await data(address: "stand-in")
        #expect(preview.canSend)
        #expect(preview.transactionError == nil)

        // the order is created: its deposit is confirmation data of its own, which the flow checks and sends
        let deposit = await data(address: "deposit")
        #expect(deposit.canSend)
        #expect(backend.prepareCalls.value == 0)

        #expect(try await deposit.commit() == ["hash"])

        #expect(backend.requests.map(\.address) == ["deposit"])
        #expect(backend.requests.map(\.amount) == [.value(1)])
        #expect(backend.committed == backend.prepared.map(\.id))
        #expect(backend.discarded.isEmpty)
    }

    /// A preview whose estimate keeps failing has neither a fee nor a build to wait for: it shows the failure, and
    /// cannot be sent.
    @Test func aPreviewThatIsNeverBuiltShowsWhyItHasNoEstimate() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)

        let snapshot = await session.snapshot(request: Self.request()) { throw MoneroCoreError.transactionEstimationFailed("x") }
        let preview = MoneroSendHandler.SendData(
            token: Self.token, request: Self.request(), coinRate: Self.coinRate, session: session,
            prepared: snapshot.prepared, transactionError: snapshot.error, estimatedFee: snapshot.estimatedFee, estimateError: snapshot.estimateError
        )

        guard case MoneroCoreError.transactionEstimationFailed? = preview.transactionError else {
            throw TestError.unexpected
        }
        #expect(!preview.canSend)
        #expect(session.isDeferred(request: Self.request()))
        #expect(backend.prepareCalls.value == 0)

        await #expect(throws: MoneroSendHandler.SendError.invalidData) {
            _ = try await preview.commit()
        }
        #expect(backend.prepareCalls.value == 0)
    }

    @Test func anEstimateOfShortFundsIsTheErrorAndIsAskedAgainByTheNextLoad() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)

        let failed = await session.snapshot(request: Self.request()) { throw MoneroCoreError.insufficientFunds("1") }
        #expect(failed.error != nil)
        #expect(failed.estimatedFee == nil)
        #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
        #expect(backend.prepareCalls.value == 0)

        let transaction = try await Self.open(session)
        #expect(backend.prepared == [transaction])
    }

    @Test func aCancelledLoadStartsNothing() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)

        // the screen cancels the load while it waits for the estimate
        let cancelled = await Task {
            await session.snapshot(request: Self.request()) {
                withUnsafeCurrentTask { $0?.cancel() }
                return 1
            }
        }.value

        #expect(cancelled.error is CancellationError)
        #expect(session.isNew(request: Self.request()))
        #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
        #expect(backend.prepareCalls.value == 0)
    }

    @Test func aFailedBuildIsReportedByTheReload() async throws {
        let backend = FakeBackend(prepareErrors: [MoneroCoreError.insufficientFunds("1")])
        let session = Self.session(backend)

        _ = await Self.snapshot(session)
        #expect(session.reloadInterval == 0)

        guard case MoneroCoreError.insufficientFunds? = await Self.snapshot(session).error else {
            throw TestError.unexpected
        }
        #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
    }

    @Test func anExactAmountBuiltAsASendOfEverythingIsAFailedBuild() async throws {
        let backend = FakeBackend(sweeps: true)
        let refreshes = Counter()
        let session = Self.session(backend, refreshes: refreshes)

        _ = await Self.snapshot(session)

        await #expect(throws: MoneroWalletError.invalidAmount) {
            _ = try await session.commitBuilt(request: Self.request())
        }

        #expect(backend.committed.isEmpty)
        #expect(backend.discarded == backend.prepared.map(\.id))
        #expect(await Self.snapshot(session).error as? MoneroWalletError == .invalidAmount)

        // a send of everything is what it asked for
        let everything = Self.session(backend)
        let transaction = try await Self.open(everything, request: Self.request(amount: .all(1)))
        #expect(transaction.isSweep)
    }

    @Test func aRefreshBuildsAgainWaitsForItAndFreesThePreviousTransaction() async throws {
        let backend = FakeBackend(fees: [30, 40])
        let refreshes = Counter()
        let session = Self.session(backend, refreshes: refreshes)
        let first = try await Self.open(session)

        let second = try #require(await Self.snapshot(session).prepared)

        #expect(second.id != first.id)
        #expect(second.fee == 40)
        #expect(backend.discarded == [first.id])
        #expect(refreshes.value == 0)
    }

    @Test func aChangedPriorityDuringABuildIsEstimatedAndBuiltAnewAndTheOldBuildIsFreed() async throws {
        let backend = FakeBackend(fees: [30, 50])
        let estimates = Counter()
        let session = Self.session(backend)
        let high = Self.request(priority: .high)

        backend.gate.close()
        _ = await Self.snapshot(session, estimates: estimates)
        #expect(session.reloadInterval == 0)
        try await Self.until { backend.prepareCalls.value == 1 }

        // the priority changes while the first build runs: the estimate again, then its own build
        let changed = await Self.snapshot(session, request: high, estimates: estimates)
        #expect(changed.estimatedFee != nil)
        #expect(changed.prepared == nil)
        #expect(estimates.value == 2)
        #expect(session.reloadInterval == 0)
        backend.gate.open()

        let built = try #require(await Self.snapshot(session, request: high).prepared)

        try await Self.until { backend.prepared.count == 2 }
        let ofHigh = try #require(backend.requests.firstIndex(of: high))
        #expect(built == backend.prepared[ofHigh])
        // the transaction of the old priority is freed, never shown or sent
        try await Self.until { backend.discarded.count == 1 }
        #expect(backend.discarded == [backend.prepared[1 - ofHigh].id])
    }

    @Test func aBuildReplacedBeforeItReachedTheKitPreparesNothingAndTheNewOneIsSent() async throws {
        let backend = FakeBackend(fees: [50])
        let lookups = Counter()
        let lookupGate = Gate()
        // the backend is looked up by a build right before it prepares: the first build is held there
        let session = MoneroPreparedSendSession(openTimeout: 0.2, openInterval: 0.05) {
            lookups.increment()
            lookupGate.pass()
            return backend
        }
        let high = Self.request(priority: .high)

        lookupGate.close()
        _ = await Self.snapshot(session)
        #expect(session.reloadInterval == 0)
        try await Self.until { lookups.value == 1 }

        // the priority changes before the first build has reached the kit: its build starts, and waits its turn
        _ = await Self.snapshot(session, request: high)
        #expect(session.reloadInterval == 0)
        lookupGate.open()

        let built = try #require(await Self.snapshot(session, request: high).prepared)

        // the replaced build prepared nothing, before or after: the kit holds the transaction the screen shows
        #expect(lookups.value == 2)
        #expect(backend.requests == [high])
        #expect(backend.prepared == [built])
        #expect(backend.discarded.isEmpty)

        _ = try await session.commit(shown: built, request: high)
        #expect(backend.committed == [built.id])
        #expect(backend.requests == [high])
    }

    // MARK: - Session: slide on the estimate

    @Test func aSlideOnTheEstimateWaitsForTheBuildAndCommitsItWhateverItsFee() async throws {
        let backend = FakeBackend(fees: [77])
        let waits = Counter()
        let session = Self.session(backend, waits: waits)

        backend.gate.close()
        _ = await Self.snapshot(session)
        #expect(session.reloadInterval == 0)

        let commit = Task { try await session.commitBuilt(request: Self.request()) }
        try await Self.until { waits.value == 1 && backend.prepareCalls.value == 1 }
        #expect(backend.commitCalls.value == 0)
        backend.gate.open()

        #expect(try await commit.value == ["hash"])
        #expect(backend.prepared.count == 1)
        #expect(backend.prepared[0].fee == 77)
        #expect(backend.committed == [backend.prepared[0].id])
    }

    @Test func aSlideOnTheEstimateCommitsATransactionThatIsBuiltAlready() async throws {
        let backend = FakeBackend()
        let waits = Counter()
        let session = Self.session(backend, waits: waits)

        _ = await Self.snapshot(session)
        #expect(session.reloadInterval == 0)
        try await Self.until { backend.prepared.count == 1 && session.reloadInterval == 0 }

        _ = try await session.commitBuilt(request: Self.request())

        #expect(backend.committed == [backend.prepared[0].id])
        #expect(backend.prepared.count == 1)
    }

    @Test func aSlideOnTheEstimateSendsNothingWhenTheBuildFails() async throws {
        let backend = FakeBackend(prepareErrors: [MoneroCoreError.insufficientFunds("1")])
        let refreshes = Counter()
        let waits = Counter()
        let session = Self.session(backend, refreshes: refreshes, waits: waits)

        backend.gate.close()
        _ = await Self.snapshot(session)
        #expect(session.reloadInterval == 0)

        let commit = Task { try await session.commitBuilt(request: Self.request()) }
        try await Self.until { waits.value == 1 }
        backend.gate.open()

        do {
            _ = try await commit.value
            Issue.record("the commit did not throw")
        } catch {
            guard case MoneroCoreError.insufficientFunds = error else {
                throw TestError.unexpected
            }
            #expect(!error.isMaybeSent)
        }
        #expect(backend.commitCalls.value == 0)

        // the screen is asked to load again, and that load shows the build's error without another build
        #expect(refreshes.value == 1)
        guard case MoneroCoreError.insufficientFunds? = await Self.snapshot(session).error else {
            throw TestError.unexpected
        }
        #expect(backend.prepareCalls.value == 1)
    }

    @Test func aSlideOnTheEstimateSendsNothingWhenTheScreenClosesBeforeTheBuildEnds() async throws {
        let backend = FakeBackend()
        let waits = Counter()
        let session = Self.session(backend, waits: waits)

        backend.gate.close()
        _ = await Self.snapshot(session)
        #expect(session.reloadInterval == 0)

        let commit = Task { try await session.commitBuilt(request: Self.request()) }
        try await Self.until { waits.value == 1 && backend.prepareCalls.value == 1 }
        session.close()
        backend.gate.open()

        await #expect(throws: CancellationError.self) {
            _ = try await commit.value
        }

        // the transaction the build still returned is freed, not sent
        try await Self.until { backend.discarded.count == 1 }
        #expect(backend.commitCalls.value == 0)
        #expect(backend.discarded == backend.prepared.map(\.id))
    }

    // MARK: - Session: slide on the built transaction

    @Test func theSlideCommitsTheShownTransaction() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)
        let shown = try await Self.open(session)

        let hashes = try await session.commit(shown: shown, request: Self.request())

        #expect(hashes == ["hash"])
        #expect(backend.committed == [shown.id])

        // a sent transaction is not freed, and nothing is built after it
        session.close()
        #expect(backend.discarded.isEmpty)
        #expect(backend.prepared.count == 1)
    }

    @Test func aSlideDuringARefreshCommitsTheRebuiltTransactionAlsoWithAnotherFee() async throws {
        let backend = FakeBackend(fees: [30, 45])
        let refreshes = Counter()
        let waits = Counter()
        let session = Self.session(backend, refreshes: refreshes, waits: waits)
        let shown = try await Self.open(session)

        // opening the screen may have waited for the first build
        let waited = waits.value

        backend.gate.close()
        let refresh = Task { await session.load(request: Self.request()) }
        try await Self.until { waits.value == waited + 1 && backend.prepareCalls.value == 2 }
        let commit = Task { try await session.commit(shown: shown, request: Self.request()) }
        try await Self.until { waits.value == waited + 2 }
        #expect(backend.commitCalls.value == 0)
        backend.gate.open()

        _ = await refresh.value
        _ = try await commit.value

        #expect(backend.prepared.count == 2)
        #expect(backend.prepared[1].fee == 45)
        #expect(backend.committed == [backend.prepared[1].id])
        #expect(refreshes.value == 0)
    }

    @Test func aSlideDuringARefreshSendsNothingWhenTheAmountChanged() async throws {
        let backend = FakeBackend(amounts: [1000, 990])
        let refreshes = Counter()
        let waits = Counter()
        let session = Self.session(backend, refreshes: refreshes, waits: waits)
        let shown = try await Self.open(session)

        // opening the screen may have waited for the first build
        let waited = waits.value

        backend.gate.close()
        let refresh = Task { await session.load(request: Self.request()) }
        try await Self.until { waits.value == waited + 1 && backend.prepareCalls.value == 2 }
        let commit = Task { try await session.commit(shown: shown, request: Self.request()) }
        try await Self.until { waits.value == waited + 2 }
        backend.gate.open()
        _ = await refresh.value

        await #expect(throws: MoneroPreparedSendError.outdated) {
            _ = try await commit.value
        }
        #expect(backend.commitCalls.value == 0)
        #expect(refreshes.value == 1)

        // the rebuilt transaction is shown by the next load without another build
        #expect(session.reloadInterval == 0)
        let next = try #require(await Self.snapshot(session).prepared)
        #expect(next.amount == 990)
        #expect(backend.prepared.count == 2)
    }

    @Test func anOutdatedTransactionIsBuiltAgainAndNeedsANewSlide() async throws {
        for error in [PreparedSendError.expired, .fundsChanged, .chainReorganized, .walletClosed, .superseded, .discarded] {
            let backend = FakeBackend(fees: [30, 35], commitErrors: [error])
            let refreshes = Counter()
            let session = Self.session(backend, refreshes: refreshes)
            let shown = try await Self.open(session)

            await #expect(throws: MoneroPreparedSendError.outdated) {
                _ = try await session.commit(shown: shown, request: Self.request())
            }

            // the screen is asked to load again, and starts over: estimate, then the new transaction
            #expect(refreshes.value == 1)
            let next = try await Self.open(session)

            #expect(next.fee == 35)
            #expect(backend.committed.isEmpty)
            #expect(backend.discarded.contains(shown.id))
        }
    }

    @Test func anUnreachableNodeLeavesTheSameTransactionToSlideAgainAndTheNextLoadKeepsIt() async throws {
        let backend = FakeBackend(fees: [30, 44], commitErrors: [PreparedSendError.nodeUnreachable, nil, PreparedSendError.nodeUnreachable])
        let refreshes = Counter()
        let session = Self.session(backend, refreshes: refreshes)
        let shown = try await Self.open(session)

        await #expect(throws: MoneroPreparedSendError.nodeUnreachable) {
            _ = try await session.commit(shown: shown, request: Self.request())
        }
        #expect(refreshes.value == 0)

        // the refresh that is due by then hands out the kept transaction: a build would end it
        #expect(await Self.snapshot(session).prepared == shown)
        #expect(backend.prepareCalls.value == 1)
        #expect(backend.discarded.isEmpty)

        _ = try await session.commit(shown: shown, request: Self.request())
        #expect(backend.committed == [shown.id])

        // only once: after a second failure the load after the kept one builds again
        let other = Self.session(backend)
        let again = try await Self.open(other)
        await #expect(throws: MoneroPreparedSendError.nodeUnreachable) {
            _ = try await other.commit(shown: again, request: Self.request())
        }
        #expect(await Self.snapshot(other).prepared == again)
        #expect(await Self.snapshot(other).prepared != again)
    }

    @Test func anUnclearOutcomeEndsTheSessionWithoutANewBuild() async throws {
        let errors: [Error] = [PreparedSendError.inputsAlreadySpent, PreparedSendError.rejectedByNode, PreparedSendError.outcomeUnknown, MoneroCoreError.transactionCommitFailed("x"), TestError.unexpected]

        for error in errors {
            let backend = FakeBackend(commitErrors: [error])
            let refreshes = Counter()
            let session = Self.session(backend, refreshes: refreshes)
            let shown = try await Self.open(session)

            do {
                _ = try await session.commit(shown: shown, request: Self.request())
                Issue.record("the commit did not throw")
            } catch {
                #expect(error.isMaybeSent)
            }

            // no reload is asked for, and neither a load nor a slide builds or sends anything afterwards
            #expect(refreshes.value == 0)
            #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
            #expect(await Self.snapshot(session).error?.isMaybeSent == true)

            do {
                _ = try await session.commit(shown: shown, request: Self.request())
                Issue.record("the second commit did not throw")
            } catch {
                #expect(error.isMaybeSent)
            }

            #expect(backend.prepared.count == 1)
            #expect(backend.committed.isEmpty)
        }
    }

    @Test func closingTheScreenDuringABroadcastLetsItFinishAndReportsIt() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)
        let shown = try await Self.open(session)

        backend.commitGate.close()
        let commit = Task { try await session.commit(shown: shown, request: Self.request()) }
        try await Self.until { backend.commitCalls.value == 1 }

        // the transaction is with the node already: it is neither called off nor freed
        session.close()
        #expect(backend.discarded.isEmpty)
        backend.commitGate.open()

        #expect(try await commit.value == ["hash"])
        #expect(backend.committed == [shown.id])
        #expect(backend.discarded.isEmpty)
    }

    /// The node was not reached, so the kit keeps the transaction for another slide, which a closed screen never
    /// makes: it is freed once the broadcast has ended, not while it runs.
    @Test func aBroadcastThatDidNotReachTheNodeAfterTheScreenClosedFreesItsTransaction() async throws {
        let backend = FakeBackend(commitErrors: [PreparedSendError.nodeUnreachable])
        let session = Self.session(backend)
        let shown = try await Self.open(session)

        backend.commitGate.close()
        let commit = Task { try await session.commit(shown: shown, request: Self.request()) }
        try await Self.until { backend.commitCalls.value == 1 }

        session.close()
        #expect(backend.discarded.isEmpty)
        backend.commitGate.open()

        await #expect(throws: MoneroPreparedSendError.nodeUnreachable) {
            _ = try await commit.value
        }
        #expect(backend.committed.isEmpty)
        #expect(backend.discarded == [shown.id])

        // closing again frees nothing twice
        session.close()
        #expect(backend.discarded == [shown.id])
    }

    @Test func aSecondSlideDuringABroadcastIsToldThatASendIsInProgress() async throws {
        let backend = FakeBackend()
        let refreshes = Counter()
        let session = Self.session(backend, refreshes: refreshes)
        let shown = try await Self.open(session)

        backend.commitGate.close()
        let first = Task { try await session.commit(shown: shown, request: Self.request()) }
        try await Self.until { backend.commitCalls.value == 1 }

        await #expect(throws: MoneroPreparedSendError.sendInProgress) {
            _ = try await session.commit(shown: shown, request: Self.request())
        }
        await #expect(throws: MoneroPreparedSendError.sendInProgress) {
            _ = try await session.commitBuilt(request: Self.request())
        }
        // nothing changes under the broadcast: no build, no reload
        #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
        #expect(await Self.snapshot(session).prepared == shown)
        backend.commitGate.open()

        _ = try await first.value

        #expect(backend.commitCalls.value == 1)
        #expect(backend.committed == [shown.id])
        #expect(backend.prepareCalls.value == 1)
        #expect(refreshes.value == 0)
    }

    // MARK: - Session: closing

    @Test func closingTheScreenFreesThePreparedTransaction() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)
        let shown = try await Self.open(session)

        session.close()

        #expect(backend.discarded == [shown.id])
    }

    @Test func aTransactionBuiltAfterTheScreenClosedIsFreed() async throws {
        let backend = FakeBackend()
        let session = Self.session(backend)

        backend.gate.close()
        _ = await Self.snapshot(session)
        #expect(session.reloadInterval == 0)
        try await Self.until { backend.prepareCalls.value == 1 }
        session.close()
        backend.gate.open()

        try await Self.until { backend.discarded.count == 1 }

        #expect(backend.discarded == backend.prepared.map(\.id))
        #expect(session.reloadInterval == MoneroPreparedSendSession.refreshInterval)
    }

    @Test func aTransactionIsCommittedOnlyByTheAdapterThatPreparedIt() async throws {
        // the adapter is replaced between the builds: each transaction goes to its own
        let first = FakeBackend()
        let second = FakeBackend()
        var current = first
        let session = MoneroPreparedSendSession(openTimeout: 0.2, openInterval: 0.05) { current }

        _ = try await Self.open(session)
        current = second
        let shown = try #require(await Self.snapshot(session).prepared)
        _ = try await session.commit(shown: shown, request: Self.request())

        #expect(first.committed.isEmpty)
        #expect(second.committed == [shown.id])
        #expect(shown.owner == second.preparedSendOwner)

        // and an adapter refuses one it did not prepare
        #expect(throws: MoneroPreparedSendOwnerMismatch.self) {
            _ = try first.commit(shown)
        }
    }

    /// The check `MoneroAdapter` makes before it hands a transaction to its kit.
    @Test func aTransactionGivesItsHandleOnlyToTheAdapterThatPreparedIt() throws {
        let adapterId = UUID()
        let owner = MoneroPreparedSendOwner(adapterId: adapterId, accountId: "a")
        let transaction = MoneroPreparedTransaction(id: UUID(), amount: 1000, fee: 30, transactionCount: 1, isSweep: false, owner: owner)

        try transaction.checkOwner(MoneroPreparedSendOwner(adapterId: adapterId, accountId: "a"))

        // another adapter of the same wallet (a node switch replaced the one that built it), and another wallet
        let others = [MoneroPreparedSendOwner(adapterId: UUID(), accountId: "a"), MoneroPreparedSendOwner(adapterId: adapterId, accountId: "b")]

        for other in others {
            #expect(throws: MoneroPreparedSendOwnerMismatch.self) {
                try transaction.checkOwner(other)
            }
            #expect(throws: MoneroPreparedSendOwnerMismatch.self) {
                _ = try transaction.handle(for: other)
            }
        }

        // nothing to hand to the kit without its handle
        #expect(throws: MoneroPreparedSendOwnerMismatch.self) {
            _ = try transaction.handle(for: owner)
        }
    }

    // MARK: - Swap deposit

    @Test func aDepositMustPayExactlyTheAmountTheProviderWasTold() throws {
        try MoneroSwapAmount.verify(prepared: Self.transaction(amount: 1000), requested: 1000)

        #expect(throws: MoneroSwapError.depositMismatch) {
            try MoneroSwapAmount.verify(prepared: Self.transaction(amount: 999), requested: 1000)
        }
        #expect(throws: MoneroSwapError.depositMismatch) {
            try MoneroSwapAmount.verify(prepared: Self.transaction(amount: 1001), requested: 1000)
        }
        // a sweep sends what the fee leaves, even when that happens to be the amount
        #expect(throws: MoneroSwapError.depositMismatch) {
            try MoneroSwapAmount.verify(prepared: Self.transaction(amount: 1000, isSweep: true), requested: 1000)
        }
    }

    @Test func aSwapAmountIsAnExactNumberOfPiconero() throws {
        let coinRate: Decimal = 1_000_000_000_000

        #expect(try MoneroSwapAmount.piconero(amount: .value(Decimal(string: "0.5")!), coinRate: coinRate) == 500_000_000_000)
        #expect(throws: MoneroSwapError.depositMismatch) {
            _ = try MoneroSwapAmount.piconero(amount: .all(1), coinRate: coinRate)
        }
        #expect(throws: MoneroWalletError.invalidAmount) {
            _ = try MoneroSwapAmount.piconero(amount: .value(0), coinRate: coinRate)
        }
    }

    @Test func aDepositThatDoesNotMatchIsFreedNotSent() throws {
        let backend = FakeBackend()
        let transaction = try backend.prepare(Self.request())

        try MoneroSwapBroadcaster.verify(transaction, requested: 1000, backend: backend)
        #expect(backend.discarded.isEmpty)

        #expect(throws: MoneroSwapError.depositMismatch) {
            try MoneroSwapBroadcaster.verify(transaction, requested: 1001, backend: backend)
        }
        #expect(backend.discarded == [transaction.id])
        #expect(backend.commitCalls.value == 0)
    }

    /// From the order to the broadcast: the deposit is built for the order's request, kept only when it pays what the
    /// provider was told, and what is submitted is that transaction.
    @Test func aSwapDepositIsBuiltCheckedAndThenSubmittedAsBuilt() async throws {
        let request = MoneroSendRequest(address: "deposit", amount: .value(Decimal(string: "0.000000001")!), priority: .default, memo: nil, selectedKeyImages: nil)
        let requested = try MoneroSwapAmount.piconero(amount: request.amount, coinRate: Self.coinRate)
        #expect(requested == 1000)

        func prepare(_ backend: FakeBackend) async throws -> MoneroSwapPrepared {
            try await MoneroSwapBroadcaster.prepare(request: request, requested: requested, timeout: 0.2, interval: 0.05) { backend }
        }

        // the wallet built it for another amount, or as a send of everything with the right amount: freed, nothing
        // to submit
        for refused in [FakeBackend(amounts: [999]), FakeBackend(amounts: [1000], sweeps: true)] {
            do {
                _ = try await prepare(refused)
                Issue.record("the deposit was kept")
            } catch {
                #expect(error as? MoneroSwapError == .depositMismatch)
            }

            #expect(refused.prepared.count == 1)
            #expect(refused.discarded == refused.prepared.map(\.id))
            #expect(refused.commitCalls.value == 0)
        }

        // built as asked: the prepared deposit carries it and its backend, and that one is broadcast
        let backend = FakeBackend(amounts: [1000])
        let prepared = try await prepare(backend)
        #expect(backend.requests == [request])
        #expect(backend.commitCalls.value == 0)

        try MoneroSwapBroadcaster.commit(prepared.transaction, backend: prepared.backend)
        #expect(backend.committed == [prepared.transaction.id])
        #expect(backend.prepared.map(\.id) == [prepared.transaction.id])
        #expect(backend.discarded.isEmpty)
    }

    @Test func aSwapDepositIsBroadcastOnceAndOnceMoreWhenTheNodeWasNotReached() throws {
        // sent at the first try
        var backend = FakeBackend()
        var transaction = try backend.prepare(Self.request())
        try MoneroSwapBroadcaster.commit(transaction, backend: backend)
        #expect(backend.committed == [transaction.id])
        #expect(backend.commitCalls.value == 1)

        // the node was not reached: the same transaction once more
        backend = FakeBackend(commitErrors: [PreparedSendError.nodeUnreachable])
        transaction = try backend.prepare(Self.request())
        try MoneroSwapBroadcaster.commit(transaction, backend: backend)
        #expect(backend.committed == [transaction.id])
        #expect(backend.commitCalls.value == 2)
        #expect(backend.discarded.isEmpty)

        // still not reached: given up, and freed
        backend = FakeBackend(commitErrors: [PreparedSendError.nodeUnreachable, PreparedSendError.nodeUnreachable])
        transaction = try backend.prepare(Self.request())
        #expect(throws: PreparedSendError.nodeUnreachable) {
            try MoneroSwapBroadcaster.commit(transaction, backend: backend)
        }
        #expect(backend.commitCalls.value == 2)
        #expect(backend.committed.isEmpty)
        #expect(backend.discarded == [transaction.id])
    }

    @Test func aSwapDepositThatWasNotSentIsFreedAndOneThatMayHaveBeenIsKept() throws {
        // certainly not sent: no second try, freed, and the swap is not kept as pending
        var backend = FakeBackend(commitErrors: [PreparedSendError.fundsChanged])
        var transaction = try backend.prepare(Self.request())
        #expect(throws: PreparedSendError.fundsChanged) {
            try MoneroSwapBroadcaster.commit(transaction, backend: backend)
        }
        #expect(backend.commitCalls.value == 1)
        #expect(backend.discarded == [transaction.id])
        #expect(!PreparedSendError.fundsChanged.isMaybeSent)

        // unclear at the first try, and after a retry: no further broadcast, not freed, kept as pending
        let unclear: [[Error?]] = [
            [MoneroCoreError.transactionCommitFailed("x")],
            [PreparedSendError.rejectedByNode],
            [PreparedSendError.nodeUnreachable, MoneroCoreError.transactionCommitFailed("x")],
            // an error the kit's contract does not name is not known to be unsent
            [TestError.unexpected],
            [PreparedSendError.nodeUnreachable, TestError.unexpected],
        ]

        for errors in unclear {
            backend = FakeBackend(commitErrors: errors)
            transaction = try backend.prepare(Self.request())

            do {
                try MoneroSwapBroadcaster.commit(transaction, backend: backend)
                Issue.record("the commit did not throw")
            } catch {
                #expect(error is MaybeSentError)
            }

            #expect(backend.commitCalls.value == errors.count)
            #expect(backend.committed.isEmpty)
            #expect(backend.discarded.isEmpty)
        }
    }
}
