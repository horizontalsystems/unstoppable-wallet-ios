import Foundation
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

struct ZcashSyncStateTests {
    private func snap(_ status: SyncStatus, masked: Bool = false, recovering: Bool = false, height: Int = 1000, scanned: Int = 600) -> ZcashSyncService.Snapshot {
        ZcashSyncService.Snapshot(syncStatus: status, isSpendableMasked: masked, isRecovering: recovering, latestHeight: height, scannedHeight: scanned)
    }

    @Test func upToDateWithMaskShowsSyncingWithoutNumbers() {
        let mapped = ZcashSyncService.mapState(snap(.upToDate, masked: true), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: nil, remaining: nil, lastBlockDate: nil))
        #expect(mapped.effectiveSpendable == false)
    }

    @Test func upToDateWithoutMaskIsSyncedAndSpendable() {
        let mapped = ZcashSyncService.mapState(snap(.upToDate), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .synced)
        #expect(mapped.effectiveSpendable == true)
    }

    @Test func maskedSyncingKeepsNumbersButClosesGate() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.5, true), masked: true), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 50, remaining: 200, lastBlockDate: nil))
        #expect(mapped.effectiveSpendable == false)
    }

    @Test func recoveringSyncingKeepsNumbersButClosesGate() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.5, true), recovering: true), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 50, remaining: 200, lastBlockDate: nil))
        #expect(mapped.effectiveSpendable == false)
    }

    @Test func syncingSpendableThenMaskedUpToDateClosesGate() {
        let first = ZcashSyncService.mapState(snap(.syncing(0.5, true)), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(first.effectiveSpendable == true)
        let second = ZcashSyncService.mapState(snap(.upToDate, masked: true), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(second.effectiveSpendable == false)
    }

    @Test func errorUnderMaskStaysNotSynced() {
        let mapped = ZcashSyncService.mapState(snap(.error(AppError.unknownError), masked: true), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state.isNotSynced)
    }

    @Test func errorWhenStallTerminalKeepsStalledError() {
        let mapped = ZcashSyncService.mapState(snap(.error(AppError.unknownError)), started: true, lastBlockHeight: 1000, stallTerminal: true)
        guard case let .notSynced(error) = mapped.state, (error as? ZcashAppError)?.reason == .syncStalled else {
            Issue.record("expected syncStalled")
            return
        }
    }

    @Test func syncingWithoutProgressWhenStallTerminalKeepsStalledError() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.5, false)), started: true, lastBlockHeight: 1000, stallTerminal: true)
        guard case let .notSynced(error) = mapped.state, (error as? ZcashAppError)?.reason == .syncStalled else {
            Issue.record("expected syncStalled")
            return
        }
    }

    @Test func syncingRemainingComesFromScannedHeight() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.5, false), height: 1000, scanned: 600), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 50, remaining: 200, lastBlockDate: nil))
    }

    // 8.2.0: progress covers the current catch-up only, so a 10% catch-up of a long-lived wallet
    // must not extrapolate a count from the birthday
    @Test func shortCatchUpScalesUnscannedRange() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.1, false), height: 3_000_000, scanned: 2_999_700), started: true, lastBlockHeight: 3_000_000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 10, remaining: 270, lastBlockDate: nil))
    }

    /// recent-first recovery: the fully scanned height stays near the birthday while progress climbs
    @Test func recoveryCountShrinksWithProgress() {
        let early = ZcashSyncService.mapState(snap(.syncing(0.5, false), height: 3_664_961, scanned: 2_680_000), started: true, lastBlockHeight: 3_664_961, stallTerminal: false)
        let late = ZcashSyncService.mapState(snap(.syncing(0.91, false), height: 3_664_961, scanned: 2_680_000), started: true, lastBlockHeight: 3_664_961, stallTerminal: false)
        #expect(early.state == .syncing(progress: 50, remaining: 492_480, lastBlockDate: nil))
        #expect(late.state == .syncing(progress: 91, remaining: 88646, lastBlockDate: nil))
    }

    @Test func unknownScannedHeightShowsNoCount() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.4, false), scanned: 0), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 40, remaining: nil, lastBlockDate: nil))
    }

    @Test func progressDropAfterEngineRestartIsMappedAsIs() {
        let before = ZcashSyncService.mapState(snap(.syncing(0.9, false), scanned: 900), started: true, lastBlockHeight: 1000, stallTerminal: false)
        let after = ZcashSyncService.mapState(snap(.syncing(0.2, false), scanned: 900), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(before.state == .syncing(progress: 90, remaining: 10, lastBlockDate: nil))
        #expect(after.state == .syncing(progress: 20, remaining: 80, lastBlockDate: nil))
    }

    // MARK: - a lost connection (SDK 9.0.0 reports it for a synced wallet too)

    @Test func disconnectAfterTheFirstSyncIsAWaitNotAFailure() {
        let mapped = ZcashSyncService.mapState(snap(.error(ZODLSwiftWalletSDK.ZcashError.synchronizerDisconnected)), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: nil, remaining: nil, lastBlockDate: nil))
        #expect(mapped.effectiveSpendable == false)
    }

    @Test func disconnectBeforeTheFirstSyncStaysIdle() {
        let mapped = ZcashSyncService.mapState(snap(.error(ZODLSwiftWalletSDK.ZcashError.synchronizerDisconnected)), started: false, lastBlockHeight: 0, stallTerminal: false)
        #expect(mapped.state == .idle)
    }

    @Test func aSyncThatKeepsFailingIsNotSynced() {
        let mapped = ZcashSyncService.mapState(snap(.error(ZODLSwiftWalletSDK.ZcashError.rustSlipstreamSyncFailed(1000))), started: true, lastBlockHeight: 1000, stallTerminal: false)
        guard case .notSynced = mapped.state else {
            Issue.record("got \(mapped.state)")
            return
        }
    }

    @Test func aTerminalStallOutranksTheDisconnectWait() {
        let mapped = ZcashSyncService.mapState(snap(.error(ZODLSwiftWalletSDK.ZcashError.synchronizerDisconnected)), started: true, lastBlockHeight: 1000, stallTerminal: true)
        guard case .notSynced = mapped.state else {
            Issue.record("got \(mapped.state)")
            return
        }
    }
}
