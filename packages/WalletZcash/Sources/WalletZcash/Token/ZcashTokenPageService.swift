import Combine
import Foundation
import WalletCore

/// The two balances the Zcash page shows on their own rows, in ZEC.
public struct ZcashBalanceSnapshot: Equatable, Sendable {
    public let transparent: Decimal
    public let orchard: Decimal
}

/// The outcome of a rescan from a new birthday height.
public enum ZcashRescanResult: Sendable {
    case done
    /// No rescan was started: the wallet has no running adapter, it is still preparing, or a rescan of it is running.
    case unavailable
    /// The wipe failed; nothing was saved. The text is the error's description.
    case failed(String)
}

/// The balances, the sync state and the birthday height of a Zcash wallet, for the host's token page. Meant for the
/// main thread; it is not `Sendable`.
public final class ZcashTokenPageService {
    private let wallet: Wallet
    private let adapter: ZcashAdapter
    private let restoreSettingsManager: RestoreSettingsManager
    private let adapterManager: AdapterManager
    private let accountManager: AccountManager

    /// The accounts whose ZEC wallet is being rescanned. Single-flight: a second wipe while one is running is silently
    /// dropped by the SDK's hook set (its Hook equality ignores the payload), leaving a publisher that never completes,
    /// and two concurrent wipes race on the same files. So a second rescan of the same wallet is refused while one runs,
    /// from any page or service instance.
    @MainActor
    private static var rescanningAccountIds = Set<String>()

    init(wallet: Wallet, adapter: ZcashAdapter, restoreSettingsManager: RestoreSettingsManager, adapterManager: AdapterManager, accountManager: AccountManager) {
        self.wallet = wallet
        self.adapter = adapter
        self.restoreSettingsManager = restoreSettingsManager
        self.adapterManager = adapterManager
        self.accountManager = accountManager
    }

    private static func snapshot(balanceData: ZcashBalanceData) -> ZcashBalanceSnapshot {
        ZcashBalanceSnapshot(transparent: balanceData.transparent, orchard: balanceData.orchard)
    }
}

public extension ZcashTokenPageService {
    var balance: ZcashBalanceSnapshot {
        Self.snapshot(balanceData: adapter.zCashBalanceData)
    }

    /// Emits on the adapter's queue on every balance change; no replay.
    var balancePublisher: AnyPublisher<ZcashBalanceSnapshot, Never> {
        adapter.zCashBalanceDataPublisher
            .map { Self.snapshot(balanceData: $0) }
            .eraseToAnyPublisher()
    }

    /// Emits when the sync state changes: read `ironwoodActive`, `fundsSpendable` and `birthdayHeight` again. Emits
    /// on the adapter's queue; no replay.
    var stateUpdatedPublisher: AnyPublisher<Void, Never> {
        adapter.balanceStateUpdatedPublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    var ironwoodActive: Bool {
        adapter.isIronwoodActive
    }

    /// False while the SDK does not state a spendable value (mask, recovery).
    var fundsSpendable: Bool {
        adapter.areFundsSpendable
    }

    /// The stored height, else the one the running wallet syncs from; the SDK may move a new wallet's height after
    /// prepare.
    var birthdayHeight: Int {
        // A wallet enabled without a stored height still syncs from somewhere; showing that
        // height keeps the rescan entry point reachable for it.
        restoreSettingsManager.settings(accountId: wallet.account.id, blockchainType: wallet.token.blockchainType).birthdayHeight ?? adapter.birthdayHeight
    }

    /// The balance above which a transparent or an Orchard balance gets its row.
    var rowThreshold: Decimal {
        ZcashAdapter.minimalThreshold
    }

    var migrationEnabled: Bool {
        ZcashMigrator.migrationEnabled
    }

    /// Shields the transparent balance to the wallet's own unified address, both read now.
    func shieldSendData() -> SendData {
        ZcashPlugin.shieldSendData(amount: adapter.zCashBalanceData.transparent, address: adapter.uAddress?.stringEncoded)
    }

    func migrationSendData() -> SendData {
        .zcashMigration
    }

    /// Wipes the wallet's data, saves the height and recreates the active account's Zcash adapters, in that order, on
    /// the main queue. Not cancellable: it finishes even when the caller's task is cancelled. A failed save is not
    /// reported; the wallet then rescans from the old height.
    ///
    /// The active account's Zcash adapters are recreated only while the rescanned wallet's account is the active one:
    /// after a switch to another account the height is saved all the same and the wallet scans from it when its adapter
    /// is next created. For an account deleted during the wipe neither happens: it has no wallet left to scan from the
    /// height, so a save would only add a row for an account that no longer exists. The result is `.done` in all cases.
    ///
    /// The same holds while the app waits to clear its accounts after the device passcode was removed: `account(id:)`
    /// hides every account then, so the height is not saved and no adapter is recreated, even for an existing account.
    /// The result is still `.done`; should the passcode come back, the wallet rescans from the old height.
    ///
    /// Refused with `.unavailable` while a rescan of the same wallet runs, and for an adapter this process has already
    /// wiped, which stays in the adapter map until the asynchronous recreate or an account switch replaces it.
    @MainActor
    func rescan(birthdayHeight: Int) async -> ZcashRescanResult {
        let accountId = wallet.account.id

        // The stored adapter goes stale after a recreate; wiping through it would delete
        // the databases out from under the freshly created live adapter.
        guard !Self.rescanningAccountIds.contains(accountId),
              let live = adapterManager.adapter(for: wallet) as? ZcashAdapter, !live.isPreparing, !live.wipedForRescan
        else {
            return .unavailable
        }

        Self.rescanningAccountIds.insert(accountId)
        defer {
            Self.rescanningAccountIds.remove(accountId)
        }

        live.wipedForRescan = true

        let wallet = wallet
        let restoreSettingsManager = restoreSettingsManager
        let adapterManager = adapterManager
        let accountManager = accountManager
        let wipe = live.wipe()

        return await withCheckedContinuation { continuation in
            let box = CancellableBox()

            box.cancellable = wipe
                .receive(on: DispatchQueue.main)
                .sink(receiveCompletion: { completion in
                    switch completion {
                    case .finished:
                        // a deleted account has no wallet left to scan from the height: a save would only add a row
                        // for an account that no longer exists, and its adapters are not recreated either
                        if accountManager.account(id: wallet.account.id) != nil {
                            let blockchainType = wallet.token.blockchainType
                            // saved first: the recreated adapter, or the next one created for this wallet, reads the
                            // stored height
                            restoreSettingsManager.save(settings: [.birthdayHeight: String(birthdayHeight)], account: wallet.account, blockchainType: blockchainType)

                            // a recreate rebuilds the Zcash adapters of the active account: after a switch it would
                            // restart the other account's adapter
                            if accountManager.activeAccount?.id == wallet.account.id {
                                adapterManager.recreateAdapter(blockchainType: blockchainType)
                            }
                        }

                        continuation.resume(returning: .done)
                    case let .failure(error):
                        // nothing was wiped for sure: the adapter may be rescanned again
                        live.wipedForRescan = false
                        continuation.resume(returning: .failed(error.smartDescription))
                    }

                    box.cancellable = nil
                }, receiveValue: { _ in })
        }
    }
}

/// Keeps a subscription alive until it completes; touched on the main queue only.
private final class CancellableBox {
    var cancellable: AnyCancellable?
}

public extension ZcashPlugin {
    /// nil unless `adapter` is a Zcash adapter. Every ZEC wallet has the Zcash page, with its birthday height and
    /// shielding. Requires a bootstrapped plugin.
    func tokenPageService(wallet: Wallet, adapter: IAdapter) -> ZcashTokenPageService? {
        guard let adapter = adapter as? ZcashAdapter else {
            return nil
        }

        return ZcashTokenPageService(wallet: wallet, adapter: adapter, restoreSettingsManager: restoreSettingsManager, adapterManager: adapterManager, accountManager: accountManager)
    }
}
