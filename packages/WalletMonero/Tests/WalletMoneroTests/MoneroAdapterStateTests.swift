import MoneroKit
import Testing
import WalletCore
@testable import WalletMonero

struct MoneroAdapterStateTests {
    @Test func aKitThatHasNotStartedYetIsConnecting() {
        #expect(MoneroAdapter.adapterState(kitState: .notSynced(error: .notStarted)) == .connecting)
    }

    @Test(arguments: [false, true])
    func aConnectingKitIsConnecting(waiting: Bool) {
        #expect(MoneroAdapter.adapterState(kitState: .connecting(waiting: waiting)) == .connecting)
    }

    @Test(arguments: [WalletStateError.startError("x"), .startError(nil), .statusError("x")])
    func aKitThatReportsAFailureIsNotSynced(error: WalletStateError) {
        #expect(MoneroAdapter.adapterState(kitState: .notSynced(error: error)).isNotSynced)
    }

    @Test func aKitWithoutItsDaemonIsNotSynced() {
        #expect(MoneroAdapter.adapterState(kitState: .idle(daemonReachable: false)).isNotSynced)
    }

    @Test func syncingNeverLooksFinished() {
        let state = MoneroAdapter.adapterState(kitState: .syncing(progress: 100, remainingBlocksCount: 0))

        #expect(state == .syncing(progress: 99, remaining: 1, lastBlockDate: nil))
    }

    @Test func aSyncedKitIsSynced() {
        #expect(MoneroAdapter.adapterState(kitState: .synced(lastBlockHeight: 1)) == .synced)
    }
}
