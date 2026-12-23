import Foundation
import GRDB
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

/// The shielding prompt: asked once per new transparent balance above the threshold, after the sync, for a wallet that
/// can shield; the balance counts as offered only once the host reports the prompt presented.
struct ZcashTransparentAlertTests {
    private static let above = ZcashAdapter.minimalThreshold + 0.001

    private final class Collector {
        var acknowledgements = [() -> Void]()
    }

    private struct Subject {
        let service: ZcashBalanceService
        let storage: ZcashAdapterStorage
        let collector: Collector
        let queue: DispatchQueue
        let uniqueId: String

        var lastAlerted: Decimal? {
            (try? storage.alertState(id: uniqueId))?.lastAlertedBalance
        }

        var requestCount: Int {
            collector.acknowledgements.count
        }

        func update(_ balance: Decimal, syncStatus: SyncStatus = .upToDate) {
            queue.sync {
                service.handleTransparentUpdates(oldBalance: 0, newBalance: balance, syncStatus: syncStatus)
            }
        }

        /// The host presented the latest prompt; waits until the service has recorded it.
        func presentLatest() {
            collector.acknowledgements.last?()
            queue.sync {}
        }

        func updateAndPresent(_ balance: Decimal) {
            update(balance)
            presentLatest()
        }
    }

    private func makeSubject(canShield: Bool = true) throws -> Subject {
        let uniqueId = UUID().uuidString
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("zcash-transparent-alert-tests-\(UUID().uuidString).sqlite").path
        let storage = try ZcashAdapterStorage(dbPool: DatabasePool(path: path))
        let migrator = ZcashMigrator(
            uniqueId: uniqueId,
            threshold: ZcashAdapter.minimalThreshold,
            network: ZcashNetworkBuilder.network(for: .mainnet),
            storage: storage,
            logger: nil
        )
        let queue = DispatchQueue(label: "zcash-transparent-alert-tests")
        let collector = Collector()
        let service = try ZcashBalanceService(uniqueId: uniqueId, storage: storage, migrator: migrator, canShield: canShield, logger: nil, queue: queue) { request in
            if case let .shieldSuggested(_, _, onPresented) = request {
                collector.acknowledgements.append(onPresented)
            }
        }

        return Subject(service: service, storage: storage, collector: collector, queue: queue, uniqueId: uniqueId)
    }

    @Test func requestsOnceAboveThreshold() throws {
        let subject = try makeSubject()

        subject.update(Self.above)

        #expect(subject.requestCount == 1)
        #expect(subject.lastAlerted == nil)

        subject.presentLatest()

        #expect(subject.lastAlerted == Self.above)
    }

    @Test func doesNotRepeatAtTheSameBalance() throws {
        let subject = try makeSubject()

        subject.updateAndPresent(Self.above)
        subject.update(Self.above)

        #expect(subject.requestCount == 1)
    }

    @Test func doesNotRepeatWhilePending() throws {
        let subject = try makeSubject()

        subject.update(Self.above)
        subject.update(Self.above)

        #expect(subject.requestCount == 1)
    }

    @Test func requestsAgainWhenTheBalanceGrows() throws {
        let subject = try makeSubject()
        let larger = Self.above + 1

        subject.updateAndPresent(Self.above)
        subject.updateAndPresent(larger)

        #expect(subject.requestCount == 2)
        #expect(subject.lastAlerted == larger)
    }

    @Test func resetsSilentlyAtOrBelowThreshold() throws {
        let subject = try makeSubject()

        subject.updateAndPresent(Self.above)
        subject.update(ZcashAdapter.minimalThreshold)

        #expect(subject.requestCount == 1)
        #expect(subject.lastAlerted == 0)

        subject.updateAndPresent(Self.above)

        #expect(subject.requestCount == 2)
        #expect(subject.lastAlerted == Self.above)
    }

    @Test func neverRequestsForAViewingKey() throws {
        let subject = try makeSubject(canShield: false)

        subject.update(Self.above)

        #expect(subject.requestCount == 0)
        #expect(subject.lastAlerted == nil)
    }

    @Test func neverRequestsWhileSyncing() throws {
        let subject = try makeSubject()

        subject.update(Self.above, syncStatus: .syncing(0.5, false))
        subject.update(Self.above, syncStatus: .unprepared)

        #expect(subject.requestCount == 0)
        #expect(subject.lastAlerted == nil)
    }

    /// dropped by the host or heard by nobody: nothing is saved, and the next sync offers the same balance again
    @Test func droppedRequestStaysEligible() throws {
        let subject = try makeSubject()

        subject.update(Self.above)
        subject.update(Self.above, syncStatus: .syncing(0.5, false))
        subject.update(Self.above)

        #expect(subject.requestCount == 2)
        #expect(subject.lastAlerted == nil)
    }

    /// a sync between the request and the presentation report does not void the report
    @Test func presentationAfterASyncStillCounts() throws {
        let subject = try makeSubject()

        subject.update(Self.above)
        subject.update(Self.above, syncStatus: .syncing(0.5, false))
        subject.presentLatest()
        subject.update(Self.above)

        #expect(subject.lastAlerted == Self.above)
        #expect(subject.requestCount == 1)
    }

    /// a lower balance while a prompt is pending asks for nothing
    @Test func fallingBalanceWhilePendingMakesNoRequest() throws {
        let subject = try makeSubject()

        subject.update(Self.above + 1)
        subject.update(Self.above)

        #expect(subject.requestCount == 1)
    }
}
