import Foundation
import HsToolKit
import WalletCore
import ZODLSwiftWalletSDK

class ZcashMigrator {
    /// Orchard → Ironwood migration is live in production so users can migrate their Orchard funds.
    static let migrationEnabled = true

    private let uniqueId: String
    private let threshold: Decimal
    private let network: ZcashNetwork
    private let storage: ZcashAdapterStorage
    private let logger: HsToolKit.Logger?

    var engine: IZcashMigrationEngine?

    private var alertShown = false

    init(uniqueId: String, threshold: Decimal, network: ZcashNetwork, storage: ZcashAdapterStorage, logger: HsToolKit.Logger?) {
        self.uniqueId = uniqueId
        self.threshold = threshold
        self.network = network
        self.storage = storage
        self.logger = logger
    }

    func clearOnWipe() {
        try? storage.deleteMigrationTxs(accountId: uniqueId)
    }

    /// per-call GRDB read, no cache: the table holds a handful of rows, record mapping is paginated,
    /// and dbPool is thread-safe by itself (same pattern as the shielding alertState reads)
    func isMigrationTx(hash: String) -> Bool {
        ((try? storage.migrationTxIds(accountId: uniqueId)) ?? []).contains(hash)
    }

    /// history marker only: a row lets `isMigrationTx` label the self-send in transaction history.
    /// send-max is a normal transaction, so there is no privacy buffer to track here.
    private func save(txId: String?) {
        guard let txId, !isMigrationTx(hash: txId) else {
            return
        }
        try? storage.save(migrationTx: ZcashMigrationTx(txId: txId, accountId: uniqueId, createdAt: Date()))
    }

    /// The NU6.3 (Ironwood) activation height for the wallet's network. In DEBUG, when the
    /// "Emulate ZEC Migration" toggle is on, mainnet is forced to a low height so the migration flow
    /// can be exercised on mainnet; otherwise the real SDK/FFI activation height is used.
    var activationHeight: BlockHeight? {
        #if DEBUG
            if Self.emulateMigration, network.networkType == .mainnet {
                return 3_420_000
            }
        #endif
        // NU6.3 (Ironwood) activation heights, from zcash_protocol consensus (the SDK reads the same
        // values via the rust FFI, which the official prebuilt binary doesn't surface to Swift).
        switch network.networkType {
        case .mainnet: return 3_428_143
        case .testnet: return 4_134_000
        default: return nil
        }
    }

    #if DEBUG
        /// Off without a registered plugin (the package's tests have no `Core`); a read before registration in the app
        /// asserts.
        private static var emulateMigration: Bool {
            guard let plugin = ZcashPlugin.registered else {
                assert(ZcashTestRun.isActive, "ZcashMigrator read the emulation flag before ZcashPlugin is registered")
                return false
            }
            return plugin.settings.emulateMigration
        }
    #endif

    func ironwoodActive(latestHeight: Int) -> Bool {
        guard let activationHeight else {
            return false
        }
        return latestHeight >= activationHeight
    }

    func handleCheck(orchardBalance: Decimal, latestHeight: Int, syncStatus: SyncStatus?) -> Bool {
        // Only the active account's adapter may surface the global migration alert. An adapter from a
        // previously-selected account can outlive the switch (async synchronizer teardown) and fire a
        // late balance/state update — it must not present the sheet over the now-active account.
        // A view-only account has no engine: it cannot sign the migration, so it is never offered.
        guard engine != nil, ZcashPlugin.shared.accountManager.activeAccount?.id == uniqueId, let syncStatus, Self.isMigrationSuggestionNeeded(
            migrationEnabled: Self.migrationEnabled,
            ironwoodActive: ironwoodActive(latestHeight: latestHeight),
            syncStatus: syncStatus,
            orchardSpendable: orchardBalance,
            threshold: threshold,
            alertShown: alertShown
        ) else {
            return false
        }

        alertShown = true
        logger?.log(level: .debug, message: "Orchard funds pending migration: \(orchardBalance), showing migration alert")
        showAlert()
        return true
    }

    /// After a broadcast the swept notes become pending-spent, so orchardSpendable drops below the
    /// threshold and the predicate is false on its own — no timestamp-based suppression needed.
    static func isMigrationSuggestionNeeded(migrationEnabled: Bool, ironwoodActive: Bool, syncStatus: SyncStatus,
                                            orchardSpendable: Decimal, threshold: Decimal, alertShown: Bool) -> Bool
    {
        guard migrationEnabled, ironwoodActive, !alertShown, syncStatus == .upToDate else {
            return false
        }
        return orchardSpendable > threshold
    }

    /// read for the confirmation screen: both numbers come from the SDK proposal.
    /// `performMigration` re-proposes before broadcasting.
    func migrationProposal() async throws -> (amount: Decimal, fee: Decimal) {
        guard let engine else {
            throw ZcashWalletError.noAccountId
        }

        let quote: (amount: Zatoshi, fee: Zatoshi)
        do {
            quote = try await engine.quote()
        } catch {
            throw ZcashSendHelper.converted(error)
        }
        guard quote.amount > .zero else {
            throw ZcashWalletError.notEnough
        }
        return (amount: quote.amount.decimalValue.decimalValue, fee: quote.fee.decimalValue.decimalValue)
    }

    /// send-max sweep to the wallet's own UA. Runs as an ordinary send (the adapter wraps it in its
    /// send critical section); no stop-sync, no privacy buffer. Returns the broadcast txid.
    func performMigration() async throws -> String? {
        guard let engine else {
            throw ZcashWalletError.noAccountId
        }

        let txId: String?
        do {
            txId = try await engine.migrate()
        } catch {
            throw ZcashSendHelper.converted(error)
        }
        save(txId: txId)
        logger?.log(level: .debug, message: "Migration broadcast done, txId: \(txId ?? "unrecorded")")
        return txId
    }

    private func showAlert() {
        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(
                items: [
                    .title(icon: ThemeImage.warning, title: String(localized: "balance.token.migration.detected.title", bundle: .module)),
                    .text(text: String(localized: "balance.token.migration.detected.description", bundle: .module)),
                    .buttonGroup(.init(buttons: [
                            .init(style: .secondary, title: "button.cancel".localized) {
                                isPresented.wrappedValue = false
                            },
                            .init(style: .primary, title: String(localized: "balance.token.migrate", bundle: .module)) {
                                isPresented.wrappedValue = false

                                Coordinator.shared.present { _ in
                                    ThemeNavigationStack {
                                        MigrationSendView()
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
