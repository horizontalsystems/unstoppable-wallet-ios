import Combine
import Foundation
import MoneroKit
import WalletCore

/// One account of a Monero wallet. `unlockedBalance` is in XMR.
public struct MoneroAccountItem: Identifiable, Equatable, Sendable {
    public let index: UInt32
    public let label: String?
    public let unlockedBalance: Decimal

    public var id: UInt32 {
        index
    }
}

/// The birthday height and the accounts of a Monero wallet, for the host's token page and accounts screen. Meant for
/// the main thread; it is not `Sendable`. The reads (`accounts`, `activeAccountIndex`, `accountsPublisher` and the
/// `birthdayHeight` fallback) stay on the adapter the page opened with, while the account actions go to the adapter
/// that serves the wallet at the time of the call: after that adapter is replaced (by a node change, for example), an
/// open page shows the new state only once it is reopened.
public final class MoneroTokenPageService {
    private let wallet: Wallet
    private let adapter: MoneroAdapter
    private let restoreSettingsManager: RestoreSettingsManager
    private let adapterManager: AdapterManager

    init(wallet: Wallet, adapter: MoneroAdapter, restoreSettingsManager: RestoreSettingsManager, adapterManager: AdapterManager) {
        self.wallet = wallet
        self.adapter = adapter
        self.restoreSettingsManager = restoreSettingsManager
        self.adapterManager = adapterManager
    }

    /// The Monero adapter that serves `wallet` now; nil when it has none. Read at the moment of an account action,
    /// because a node change replaces the adapter a page was opened with. Any thread.
    private static func currentAdapter(wallet: Wallet, adapterManager: AdapterManager) -> MoneroAdapter? {
        adapterManager.adapter(for: wallet) as? MoneroAdapter
    }

    private static func accountItems(accounts: [MoneroKit.AccountInfo], decimals: Int) -> [MoneroAccountItem] {
        accounts.map { account in
            MoneroAccountItem(
                index: account.index,
                label: account.label,
                unlockedBalance: Decimal(account.balance.unlocked) / pow(10, decimals)
            )
        }
    }
}

public extension MoneroTokenPageService {
    /// The stored height, else the one the running wallet scans from.
    var birthdayHeight: Int {
        // A wallet enabled without a stored height still syncs from somewhere (the kit takes 0);
        // showing that height keeps the rescan entry point reachable for it.
        restoreSettingsManager.settings(accountId: wallet.account.id, blockchainType: wallet.token.blockchainType).birthdayHeight ?? adapter.birthdayHeight
    }

    /// Saves the height and rescans from it: the wallet's adapter is recreated. A failed save is not reported; the
    /// wallet then rescans from the old height.
    func set(birthdayHeight: Int) {
        let blockchainType = wallet.token.blockchainType

        // saved first: the recreated adapter reads the stored height
        restoreSettingsManager.save(settings: [.birthdayHeight: String(birthdayHeight)], account: wallet.account, blockchainType: blockchainType)
        adapterManager.recreateAdapter(blockchainType: blockchainType)
    }

    /// The wallet's accounts, as the kit last reported them.
    var accounts: [MoneroAccountItem] {
        Self.accountItems(accounts: adapter.accounts, decimals: wallet.token.decimals)
    }

    /// The account whose balance, addresses and transactions the wallet shows.
    var activeAccountIndex: UInt32 {
        adapter.activeAccountIndex
    }

    /// Emits the accounts each time the kit reports them, on the kit's queue.
    var accountsPublisher: AnyPublisher<[MoneroAccountItem], Never> {
        let decimals = wallet.token.decimals

        return adapter.accountsPublisher
            .map { Self.accountItems(accounts: $0, decimals: decimals) }
            .eraseToAnyPublisher()
    }

    /// Returns at once: the switch takes the wallet lock off the main thread, then the transaction lists rebuild. No
    /// kit restart. The switch goes to the Monero adapter that serves the wallet when it runs, not necessarily the one
    /// this page was opened with (a node change replaces it); with none, nothing is switched.
    func setActiveAccount(index: UInt32) {
        let wallet = wallet
        let adapterManager = adapterManager

        DispatchQueue.global(qos: .userInitiated).async {
            guard let adapter = Self.currentAdapter(wallet: wallet, adapterManager: adapterManager) else {
                return
            }

            adapter.setActiveAccount(index: index)

            DispatchQueue.main.async {
                adapterManager.reloadAdapterData()
            }
        }
    }

    /// Creates an account, named `label` without surrounding whitespace, or unnamed when that is empty, in the Monero
    /// adapter that serves the wallet when it runs; with none, nothing is created. Returns at once; a failure is not
    /// reported; the list refreshes through `accountsPublisher`.
    func createAccount(label: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let wallet = wallet
        let adapterManager = adapterManager

        DispatchQueue.global(qos: .userInitiated).async {
            _ = try? Self.currentAdapter(wallet: wallet, adapterManager: adapterManager)?.createAccount(label: trimmed.isEmpty ? nil : trimmed)
        }
    }

    /// Renames an account to `label` without surrounding whitespace, in the Monero adapter that serves the wallet when
    /// it runs; an empty name is ignored, and with no adapter nothing is renamed. Returns at once; a failure is not
    /// reported; the list refreshes through `accountsPublisher`.
    func renameAccount(index: UInt32, label: String) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            return
        }

        let wallet = wallet
        let adapterManager = adapterManager

        DispatchQueue.global(qos: .userInitiated).async {
            try? Self.currentAdapter(wallet: wallet, adapterManager: adapterManager)?.setAccountLabel(index: index, label: trimmed)
        }
    }
}

public extension MoneroPlugin {
    /// nil unless `adapter` is a Monero adapter. Every Monero wallet has the Monero page. Requires a bootstrapped
    /// plugin.
    func tokenPageService(wallet: Wallet, adapter: IAdapter) -> MoneroTokenPageService? {
        guard let adapter = adapter as? MoneroAdapter else {
            return nil
        }

        return MoneroTokenPageService(wallet: wallet, adapter: adapter, restoreSettingsManager: restoreSettingsManager, adapterManager: adapterManager)
    }
}
