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

    private let balanceSubject = PublishSubject<BalanceData>()

    weak var syncService: ZcashSyncService?

    @PostPublished var zCashBalanceData: ZcashBalanceData {
        didSet {
            balanceSubject.onNext(zCashBalanceData.balanceData)
        }
    }

    init(uniqueId: String, storage: ZcashAdapterStorage, migrator: ZcashMigrator, canShield: Bool, logger: HsToolKit.Logger?) throws {
        self.uniqueId = uniqueId
        self.storage = storage
        self.migrator = migrator
        self.canShield = canShield
        self.logger = logger

        zCashBalanceData = try storage.balanceData(id: uniqueId) ?? .empty(id: uniqueId)
    }

    var balanceData: BalanceData {
        zCashBalanceData.balanceData
    }

    /// a rescan starts from a clean slate: the cached balance belonged to the old birthday and the
    /// shielding alert must fire again for the same transparent amount
    func clearOnWipe() {
        try? storage.delete(id: uniqueId)
        try? storage.deleteAlertState(id: uniqueId)
        zCashBalanceData = .empty(id: uniqueId)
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

    private func handleTransparentUpdates(oldBalance _: Decimal, newBalance: Decimal, syncStatus: SyncStatus) {
        // handle only after syncing adapter; a viewing key cannot shield, so its transparent funds are not worth an alert
        guard canShield, syncStatus == .upToDate else {
            return
        }

        let alertState = try? storage.alertState(id: uniqueId)
        let lastAlerted = alertState?.lastAlertedBalance ?? 0

        if newBalance <= ZcashAdapter.minimalThreshold, lastAlerted > 0 {
            let resetState = ZcashTransparentAlertState(id: uniqueId, lastAlertedBalance: 0)
            try? storage.save(state: resetState)
            return
        }

        // show alert only when new
        if newBalance > lastAlerted, newBalance > ZcashAdapter.minimalThreshold {
            logger?.log(level: .debug, message: "Received transparent funds: \(lastAlerted) → \(newBalance), showing shielding alert")
            showShieldingAlert(balance: newBalance)

            let newState = ZcashTransparentAlertState(id: uniqueId, lastAlertedBalance: newBalance)
            try? storage.save(state: newState)
        }
    }

    private func showShieldingAlert(balance: Decimal) {
        let ownAddress = syncService?.uAddress?.stringEncoded
        DispatchQueue.main.async {
            Coordinator.shared.present(type: .bottomSheet) { isPresented in
                BottomSheetView(
                    items: [
                        .title(icon: ThemeImage.shieldOff, title: String(localized: "balance.token.transparent.detected.title", bundle: .module)),
                        .text(text: String(localized: "balance.token.transparent.detected.description", bundle: .module)),
                        .buttonGroup(.init(buttons: [
                                .init(style: .secondary, title: "button.cancel".localized) {
                                    isPresented.wrappedValue = false
                                },
                                .init(style: .primary, title: String(localized: "balance.token.shield", bundle: .module)) {
                                    isPresented.wrappedValue = false

                                    Coordinator.shared.present { _ in
                                        ThemeNavigationStack {
                                            ShieldSendView(amount: balance, address: ownAddress)
                                        }
                                    }
                                },
                            ],
                            alignment: .horizontal)),
                    ]
                )
            }
        }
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
