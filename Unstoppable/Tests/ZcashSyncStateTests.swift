import Foundation
import Testing
@testable import WalletCore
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
        #expect(mapped.state == .syncing(progress: 50, remaining: 400, lastBlockDate: nil))
        #expect(mapped.effectiveSpendable == false)
    }

    @Test func recoveringSyncingKeepsNumbersButClosesGate() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.5, true), recovering: true), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 50, remaining: 400, lastBlockDate: nil))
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
        guard case let .notSynced(error) = mapped.state, case AppError.zcash(reason: .syncStalled) = error else {
            Issue.record("expected syncStalled")
            return
        }
    }

    @Test func syncingWithoutProgressWhenStallTerminalKeepsStalledError() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.5, false)), started: true, lastBlockHeight: 1000, stallTerminal: true)
        guard case let .notSynced(error) = mapped.state, case AppError.zcash(reason: .syncStalled) = error else {
            Issue.record("expected syncStalled")
            return
        }
    }

    @Test func syncingRemainingComesFromScannedHeight() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.5, false), height: 1000, scanned: 600), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 50, remaining: 400, lastBlockDate: nil))
    }

    // 8.2.0: progress covers the current catch-up only, so a 10% catch-up of a long-lived wallet
    // must not extrapolate a count from the birthday
    @Test func shortCatchUpShowsOnlyBlocksLeftToScan() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.1, false), height: 3_000_000, scanned: 2_999_700), started: true, lastBlockHeight: 3_000_000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 10, remaining: 300, lastBlockDate: nil))
    }

    @Test func unknownScannedHeightShowsNoCount() {
        let mapped = ZcashSyncService.mapState(snap(.syncing(0.4, false), scanned: 0), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(mapped.state == .syncing(progress: 40, remaining: nil, lastBlockDate: nil))
    }

    @Test func progressDropAfterEngineRestartIsMappedAsIs() {
        let before = ZcashSyncService.mapState(snap(.syncing(0.9, false), scanned: 900), started: true, lastBlockHeight: 1000, stallTerminal: false)
        let after = ZcashSyncService.mapState(snap(.syncing(0.2, false), scanned: 900), started: true, lastBlockHeight: 1000, stallTerminal: false)
        #expect(before.state == .syncing(progress: 90, remaining: 100, lastBlockDate: nil))
        #expect(after.state == .syncing(progress: 20, remaining: 100, lastBlockDate: nil))
    }
}
