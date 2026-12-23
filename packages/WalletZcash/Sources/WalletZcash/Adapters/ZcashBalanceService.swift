import Foundation
import HsExtensions
import HsToolKit
import RxSwift
import WalletCore
import ZODLSwiftWalletSDK

class ZcashBalanceService {
    private let uniqueId: String
    private let storage: ZcashAdapterStorage
    private let migrator: ZcashMigrator
    private let canShield: Bool
    private let logger: HsToolKit.Logger?
    private let queue: DispatchQueue
    private let requestUI: (ZcashUIRequest) -> Void

    /// The transparent balance of the shielding prompt last requested and not yet reported handed over for
    /// presentation; no balance up to it is requested again while it is set. Forgotten when the wallet leaves the
    /// synced state, so a dropped prompt is offered again after the next sync. On `queue` only.
    private var pendingShieldBalance: Decimal?
    /// Raised by the wipe and by the reset at or below the threshold: a presentation report from before it saves
    /// nothing. On `queue` only.
    private var alertGeneration = 0

    private let balanceSubject = PublishSubject<BalanceData>()

    weak var syncService: ZcashSyncService?

    @PostPublished var zCashBalanceData: ZcashBalanceData {
        didSet {
            balanceSubject.onNext(zCashBalanceData.balanceData)
        }
    }

    /// `queue` is the queue `sync` runs on. `requestUI` receives the shielding prompt, on that queue.
    init(uniqueId: String, storage: ZcashAdapterStorage, migrator: ZcashMigrator, canShield: Bool, logger: HsToolKit.Logger?, queue: DispatchQueue, requestUI: @escaping (ZcashUIRequest) -> Void) throws {
        self.uniqueId = uniqueId
        self.storage = storage
        self.migrator = migrator
        self.canShield = canShield
        self.logger = logger
        self.queue = queue
        self.requestUI = requestUI

        zCashBalanceData = try storage.balanceData(id: uniqueId) ?? .empty(id: uniqueId)
    }

    var balanceData: BalanceData {
        zCashBalanceData.balanceData
    }

    /// a rescan starts from a clean slate: the cached balance belonged to the old birthday and the
    /// shielding alert must fire again for the same transparent amount. Called on the SDK's completion thread: the
    /// pending prompt and the alert state are cleared on `queue`, after any presentation report already queued there,
    /// and the alert generation is raised, so a later report cannot save the state again; the alert state is deleted
    /// even when this service is gone by then
    func clearOnWipe() {
        try? storage.delete(id: uniqueId)
        zCashBalanceData = .empty(id: uniqueId)

        queue.async { [weak self, storage, uniqueId] in
            self?.pendingShieldBalance = nil
            self?.alertGeneration += 1
            try? storage.deleteAlertState(id: uniqueId)
        }
    }

    var balanceDataUpdatedObservable: Observable<BalanceData> {
        balanceSubject.asObservable()
    }

    func sync(synchronizerState: SynchronizerState?, accountId: AccountUUID?, lastBlockHeight: Int) {
        guard let synchronizerState, let accountId, let visible = synchronizerState.accountsBalances[accountId] else {
            zCashBalanceData = (try? storage.balanceData(id: uniqueId)) ?? .empty(id: uniqueId)
            return
        }

        let local = synchronizerState.localAccountsBalances[accountId].map(Inputs.init(balance:))
        let balanceData = Self.compose(
            id: uniqueId,
            local: local,
            visible: Inputs(balance: visible),
            isSpendableMasked: synchronizerState.isSpendableMasked,
            isRecovering: synchronizerState.isRecovering,
            isScanLagging: Self.isScanLagging(scannedHeight: synchronizerState.fullyScannedHeight, latestHeight: synchronizerState.latestBlockHeight),
            previous: zCashBalanceData
        )
        logger?.log(level: .debug, message: "Balance from syncer: full=\(balanceData.full) available=\(balanceData.available) transparent=\(balanceData.transparent) quantumSafe=\(balanceData.quantumSafe) masked=\(synchronizerState.isSpendableMasked) recovering=\(synchronizerState.isRecovering)")

        update(balanceData: balanceData, syncStatus: synchronizerState.syncStatus, lastBlockHeight: lastBlockHeight)
    }

    private func update(balanceData: ZcashBalanceData, syncStatus: SyncStatus, lastBlockHeight: Int) {
        let oldTransparent = zCashBalanceData.transparent

        if balanceData != zCashBalanceData {
            zCashBalanceData = balanceData
            do {
                try storage.save(balanceData: balanceData)
                logger?.log(level: .debug, message: "Saved balance: transparent=\(balanceData.transparent)")
            } catch {
                logger?.log(level: .warning, message: "Failed to save balance to DB: \(error)")
            }
        }

        // migration takes precedence over shielding: at most one alert per update
        let migrationSuggested = migrator.handleCheck(orchardBalance: balanceData.orchard, latestHeight: lastBlockHeight, syncStatus: syncStatus)

        if !migrationSuggested {
            handleTransparentUpdates(oldBalance: oldTransparent, newBalance: balanceData.transparent, syncStatus: syncStatus)
        }
    }

    /// Asks for the shielding prompt once per new transparent balance above the threshold. On `queue` only.
    ///
    /// The balance is saved as alerted only when the host reports the prompt handed over for presentation
    /// (`onPresented`, saved on `queue`), even when a sync came in between; a wipe or a reset at or below the
    /// threshold voids reports from before it. A prompt is requested only for a balance above both the alerted one and
    /// the pending one, so a falling balance asks nothing while a prompt is pending. A request the host drops or nobody
    /// hears leaves the balance eligible: the pending request is forgotten when the wallet leaves the synced state or
    /// the transparent balance falls to the threshold or below, so the balance is offered again after the next sync.
    func handleTransparentUpdates(oldBalance _: Decimal, newBalance: Decimal, syncStatus: SyncStatus) {
        // a viewing key cannot shield, so its transparent funds are not worth an alert
        guard canShield else {
            return
        }

        // handle only after syncing adapter
        guard syncStatus == .upToDate else {
            pendingShieldBalance = nil
            return
        }

        let alertState = try? storage.alertState(id: uniqueId)
        let lastAlerted = alertState?.lastAlertedBalance ?? 0

        if newBalance <= ZcashAdapter.minimalThreshold {
            pendingShieldBalance = nil
            alertGeneration += 1
        }

        if newBalance <= ZcashAdapter.minimalThreshold, lastAlerted > 0 {
            let resetState = ZcashTransparentAlertState(id: uniqueId, lastAlertedBalance: 0)
            try? storage.save(state: resetState)
            return
        }

        // show alert only when new
        if newBalance > max(lastAlerted, pendingShieldBalance ?? 0), newBalance > ZcashAdapter.minimalThreshold {
            logger?.log(level: .debug, message: "Received transparent funds: \(lastAlerted) → \(newBalance), requesting shielding alert")
            pendingShieldBalance = newBalance
            let generation = alertGeneration

            requestUI(.shieldSuggested(
                sendData: ZcashPlugin.shieldSendData(amount: newBalance, address: syncService?.uAddress?.stringEncoded),
                accountId: uniqueId,
                onPresented: { [weak self] in
                    guard let self else {
                        return
                    }

                    queue.async { [weak self] in
                        self?.markPresented(balance: newBalance, generation: generation)
                    }
                }
            ))
        }
    }

    /// On `queue`. Saves `balance` as alerted unless a wipe or a reset came after the request, or a larger balance is
    /// saved already; a pending request up to `balance` is then settled.
    private func markPresented(balance: Decimal, generation: Int) {
        guard generation == alertGeneration else {
            return
        }

        if let pending = pendingShieldBalance, pending <= balance {
            pendingShieldBalance = nil
        }

        let lastAlerted = (try? storage.alertState(id: uniqueId))?.lastAlertedBalance ?? 0
        guard balance > lastAlerted else {
            return
        }

        try? storage.save(state: ZcashTransparentAlertState(id: uniqueId, lastAlertedBalance: balance))
    }
}

extension ZcashBalanceService {
    struct Inputs: Equatable {
        let shieldedTotal: Zatoshi
        let shieldedSpendable: Zatoshi
        let unshielded: Zatoshi
        let awaitingResolution: Zatoshi
        let orchardSpendable: Zatoshi
        let quantumSafe: ZcashQuantumSafeBalance

        init(shieldedTotal: Zatoshi, shieldedSpendable: Zatoshi, unshielded: Zatoshi, awaitingResolution: Zatoshi, orchardSpendable: Zatoshi, quantumSafe: ZcashQuantumSafeBalance = .zero) {
            self.shieldedTotal = shieldedTotal
            self.shieldedSpendable = shieldedSpendable
            self.unshielded = unshielded
            self.awaitingResolution = awaitingResolution
            self.orchardSpendable = orchardSpendable
            self.quantumSafe = quantumSafe
        }

        init(balance: AccountBalance) {
            self.init(
                shieldedTotal: balance.shieldedTotal(),
                shieldedSpendable: balance.shieldedSpendableValue,
                unshielded: balance.unshielded,
                awaitingResolution: balance.awaitingResolution,
                orchardSpendable: balance.orchardBalance.spendableValue,
                quantumSafe: balance.quantumSafe
            )
        }
    }

    /// Totals from the unmasked local snapshot; during recovery from the engine-reconciled visible
    /// one, which never over-shows. Spendable only when the SDK is willing to state it: under the
    /// mask and during recovery (where "spendable" carries the whole reconciled total) the cached
    /// value stays. The same holds while the scan lags the chain tip by the confirmations a spend needs:
    /// the SDK then reports nothing as spendable without raising the mask, and a zero would overwrite the
    /// cached value on every catch-up.
    ///
    /// Post-quantum funds stay out of `full` and `transparent`. During recovery the SDK reports them inside
    /// the one shielded pool and its own post-quantum balance is zero, so they are counted once either way.
    static func compose(id: String, local: Inputs?, visible: Inputs, isSpendableMasked: Bool, isRecovering: Bool, isScanLagging: Bool = false, previous: ZcashBalanceData) -> ZcashBalanceData {
        let totals = (isRecovering ? nil : local) ?? visible
        let keepsCachedAvailable = isSpendableMasked || isRecovering || isScanLagging
        let available = keepsCachedAvailable ? previous.available : visible.shieldedSpendable.decimalValue.decimalValue

        return ZcashBalanceData(
            id: id,
            full: totals.shieldedTotal.decimalValue.decimalValue,
            available: available,
            transparent: (totals.unshielded + totals.awaitingResolution).decimalValue.decimalValue,
            orchard: totals.orchardSpendable.decimalValue.decimalValue,
            quantumSafeSpendable: totals.quantumSafe.spendable.decimalValue.decimalValue,
            quantumSafeChangePending: totals.quantumSafe.changePending.decimalValue.decimalValue,
            quantumSafeValuePending: totals.quantumSafe.valuePending.decimalValue.decimalValue
        )
    }

    /// Whether the fully scanned height is behind the chain tip by the confirmations a shielded spend needs.
    /// Unknown heights (0) are not a lag: before the first sync the mask covers that state.
    static func isScanLagging(scannedHeight: Int, latestHeight: Int) -> Bool {
        scannedHeight > 0 && latestHeight > 0 && latestHeight - scannedHeight >= ZcashShieldHelper.anchorConfirmations
    }
}
