import Testing
import WalletCore
@testable import WalletZano
import ZanoKit

struct ZanoAdapterStateTests {
    @Test func aKitThatHasNotStartedYetIsConnecting() {
        #expect(ZanoAdapter.adapterState(kitState: .notSynced(error: .notStarted)) == .connecting)
    }

    @Test(arguments: [false, true])
    func aConnectingKitIsConnecting(waiting: Bool) {
        #expect(ZanoAdapter.adapterState(kitState: .connecting(waiting: waiting)) == .connecting)
    }

    @Test(arguments: [WalletStateError.startError("x"), .startError(nil), .statusError("x")])
    func aKitThatReportsAFailureIsNotSynced(error: WalletStateError) {
        #expect(ZanoAdapter.adapterState(kitState: .notSynced(error: error)).isNotSynced)
    }

    @Test func aKitWithoutItsDaemonIsNotSynced() {
        #expect(ZanoAdapter.adapterState(kitState: .idle(daemonReachable: false)) == .notSynced(error: AppError.noConnection.localizedDescription))
    }

    @Test func aKitWhoseDaemonIsReachableWhileTheWalletOpensIsConnecting() {
        #expect(ZanoAdapter.adapterState(kitState: .idle(daemonReachable: true)) == .connecting)
    }

    @Test func syncingNeverLooksFinished() {
        let state = ZanoAdapter.adapterState(kitState: .syncing(progress: 100, remainingBlocksCount: 0))

        #expect(state == .syncing(progress: 99, remaining: 1, lastBlockDate: nil))
    }

    @Test func aSyncedKitIsSynced() {
        #expect(ZanoAdapter.adapterState(kitState: .synced) == .synced)
    }
}
