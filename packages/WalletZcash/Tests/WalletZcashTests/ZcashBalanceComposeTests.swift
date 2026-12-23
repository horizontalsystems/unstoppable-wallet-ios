import Foundation
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

struct ZcashBalanceComposeTests {
    private func inputs(shieldedTotal: Int64, spendable: Int64, unshielded: Int64 = 0, awaiting: Int64 = 0, orchard: Int64 = 0) -> ZcashBalanceService.Inputs {
        .init(shieldedTotal: Zatoshi(shieldedTotal), shieldedSpendable: Zatoshi(spendable), unshielded: Zatoshi(unshielded), awaitingResolution: Zatoshi(awaiting), orchardSpendable: Zatoshi(orchard))
    }

    private let previous = ZcashBalanceData(id: "w", full: 3, available: 2, transparent: 1, orchard: 0)

    @Test func unmaskedTakesVisibleSpendableAndLocalTotals() {
        let local = inputs(shieldedTotal: 500_000_000, spendable: 400_000_000, unshielded: 200_000_000)
        let visible = inputs(shieldedTotal: 500_000_000, spendable: 400_000_000, unshielded: 200_000_000)
        let data = ZcashBalanceService.compose(id: "w", local: local, visible: visible, isSpendableMasked: false, isRecovering: false, previous: previous)
        #expect(data.full == 5)
        #expect(data.transparent == 2)
        #expect(data.available == 4)
        #expect(data.balanceData.total == 7)
    }

    @Test func maskedKeepsPreviousAvailableAndFoldsAwaitingIntoTransparent() {
        let local = inputs(shieldedTotal: 500_000_000, spendable: 400_000_000, unshielded: 200_000_000)
        let visible = inputs(shieldedTotal: 500_000_000, spendable: 0, unshielded: 0, awaiting: 200_000_000)
        let data = ZcashBalanceService.compose(id: "w", local: local, visible: visible, isSpendableMasked: true, isRecovering: false, previous: previous)
        #expect(data.available == 2) // previous, never the masked zero
        #expect(data.transparent == 2) // unshielded + awaitingResolution
        #expect(data.balanceData.total == 7)
    }

    @Test func recoveringUsesVisibleTotalsAndKeepsPreviousAvailable() {
        let local = inputs(shieldedTotal: 900_000_000, spendable: 900_000_000) // provisional, inflated
        let visible = inputs(shieldedTotal: 500_000_000, spendable: 500_000_000) // reconciled net, surfaced as "spendable"
        let data = ZcashBalanceService.compose(id: "w", local: local, visible: visible, isSpendableMasked: false, isRecovering: true, previous: previous)
        #expect(data.full == 5)
        #expect(data.available == 2) // previous, never the recovery headline
    }

    @Test func missingLocalFallsBackToVisible() {
        let visible = inputs(shieldedTotal: 500_000_000, spendable: 100_000_000, unshielded: 50_000_000)
        let data = ZcashBalanceService.compose(id: "w", local: nil, visible: visible, isSpendableMasked: false, isRecovering: false, previous: previous)
        #expect(data.full == 5)
        #expect(data.transparent == 0.5)
    }

    // spec 2026-10-14 §5.0: the available balance is everything the user will be able to spend

    @Test func balanceDataAddsTransparentAboveThreshold() {
        let data = ZcashBalanceData(id: "w", full: 2, available: 2, transparent: 5, orchard: 0)
        #expect(data.balanceData.available == 7)
        #expect(data.balanceData.total == 7)
    }

    @Test func balanceDataSkipsTransparentAtThreshold() {
        let data = ZcashBalanceData(id: "w", full: 2, available: 2, transparent: ZcashAdapter.minimalThreshold, orchard: 0)
        #expect(data.balanceData.available == 2)
        #expect(data.balanceData.total == 2 + ZcashAdapter.minimalThreshold)
    }

    @Test func balanceDataAvailableIncludesUnconfirmedPrivate() {
        let data = ZcashBalanceData(id: "w", full: 4, available: 2, transparent: 0, orchard: 0)
        #expect(data.balanceData.available == 4)
    }

    @Test func balanceDataKeepsStaleAvailableAboveFull() {
        let data = ZcashBalanceData(id: "w", full: 2, available: 3, transparent: 0, orchard: 0)
        #expect(data.balanceData.available == 3)
    }

    // MARK: - post-quantum funds and the scan lag (SDK 9.0.0)

    private func quantumSafe(spendable: Int64 = 0, changePending: Int64 = 0, valuePending: Int64 = 0) -> ZcashQuantumSafeBalance {
        ZcashQuantumSafeBalance(spendable: Zatoshi(spendable), changePending: Zatoshi(changePending), valuePending: Zatoshi(valuePending))
    }

    @Test func spendablePostQuantumFundsAreAvailableAndAllOfThemCountInTheTotal() {
        let visible = ZcashBalanceService.Inputs(
            shieldedTotal: Zatoshi(1_000_000_000), shieldedSpendable: Zatoshi(1_000_000_000), unshielded: .zero, awaitingResolution: .zero,
            orchardSpendable: .zero, quantumSafe: quantumSafe(spendable: 300_000_000, changePending: 100_000_000, valuePending: 100_000_000)
        )
        let data = ZcashBalanceService.compose(id: "w", local: visible, visible: visible, isSpendableMasked: false, isRecovering: false, previous: previous)

        #expect(data.full == 10) // private funds only
        #expect(data.transparent == 0) // nothing to shield: shielding never spends them
        #expect(data.quantumSafeSpendable == 3)
        #expect(data.quantumSafe == 5)
        #expect(data.balanceData.total == 15)
        #expect(data.balanceData.available == 13) // the private funds and the post-quantum ones a payment can spend now
    }

    @Test func postQuantumFundsAloneOfferNoShielding() {
        let visible = ZcashBalanceService.Inputs(
            shieldedTotal: .zero, shieldedSpendable: .zero, unshielded: .zero, awaitingResolution: .zero,
            orchardSpendable: .zero, quantumSafe: quantumSafe(spendable: 500_000_000)
        )
        let data = ZcashBalanceService.compose(id: "w", local: visible, visible: visible, isSpendableMasked: false, isRecovering: false, previous: .empty(id: "w"))

        #expect(ZcashShieldHelper.shieldable(transparent: data.transparent, threshold: ZcashAdapter.minimalThreshold) == 0)
        #expect(data.balanceData.total == 5)
        #expect(data.balanceData.available == 5)
    }

    @Test func recoveringCountsPostQuantumFundsOnce() {
        // during a restore the SDK reports them inside the one shielded pool and its own post-quantum balance is zero
        let local = ZcashBalanceService.Inputs(
            shieldedTotal: Zatoshi(500_000_000), shieldedSpendable: .zero, unshielded: .zero, awaitingResolution: .zero,
            orchardSpendable: .zero, quantumSafe: quantumSafe(spendable: 200_000_000)
        )
        let visible = inputs(shieldedTotal: 700_000_000, spendable: 700_000_000)
        let data = ZcashBalanceService.compose(id: "w", local: local, visible: visible, isSpendableMasked: false, isRecovering: true, previous: previous)

        #expect(data.full == 7)
        #expect(data.quantumSafe == 0)
        #expect(data.balanceData.total == 7)
    }

    @Test func scanLagKeepsTheCachedAvailable() {
        // the SDK reports nothing as spendable while the scan is behind the tip, without raising the mask
        let visible = inputs(shieldedTotal: 500_000_000, spendable: 0)
        let data = ZcashBalanceService.compose(id: "w", local: visible, visible: visible, isSpendableMasked: false, isRecovering: false, isScanLagging: true, previous: previous)
        #expect(data.available == 2)

        let caughtUp = ZcashBalanceService.compose(id: "w", local: visible, visible: visible, isSpendableMasked: false, isRecovering: false, isScanLagging: false, previous: previous)
        #expect(caughtUp.available == 0)
    }

    @Test func scanLagStartsAtTheConfirmationsASpendNeeds() {
        #expect(!ZcashBalanceService.isScanLagging(scannedHeight: 998, latestHeight: 1000))
        #expect(ZcashBalanceService.isScanLagging(scannedHeight: 997, latestHeight: 1000))
        #expect(!ZcashBalanceService.isScanLagging(scannedHeight: 0, latestHeight: 1000)) // unknown: the mask covers it
        #expect(!ZcashBalanceService.isScanLagging(scannedHeight: 1000, latestHeight: 0))
    }
}
