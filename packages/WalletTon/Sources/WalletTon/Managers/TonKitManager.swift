import Combine
import Foundation
import MarketKit
import TonKit
import TonSwift
import WalletCore

class TonKitManager {
    private let restoreStateManager: RestoreStateManager
    private let walletManager: WalletManager
    private let autoEnableTokensOnReceive: Bool
    private let signingKeyProvider: (WalletCore.Account, KeyRef) throws -> SigningKey

    private var jettonBalanceCancellable: AnyCancellable?
    private var eventCancellable: AnyCancellable?

    private weak var _tonKit: TonKit.Kit?
    private var currentAccount: WalletCore.Account?

    private let queue: DispatchQueue

    init(
        restoreStateManager: RestoreStateManager, walletManager: WalletManager, appLabel: String, autoEnableTokensOnReceive: Bool,
        signingKeyProvider: @escaping (WalletCore.Account, KeyRef) throws -> SigningKey
    ) {
        self.restoreStateManager = restoreStateManager
        self.walletManager = walletManager
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        self.signingKeyProvider = signingKeyProvider
        queue = DispatchQueue(label: "\(appLabel).ton-kit-manager", qos: .userInitiated)
    }

    private func _tonKit(account: WalletCore.Account) throws -> TonKit.Kit {
        if let _tonKit, let currentAccount, currentAccount == account {
            return _tonKit
        }

        let address: TonSwift.Address

        if case let .tonAddress(_address) = account.type {
            address = try TonSwift.Address.parse(_address)
        } else {
            address = try contract(account: account).address()
        }

        let tonKit = try TonKit.Kit.instance(
            address: address,
            network: Self.network,
            walletId: account.id,
            minLogLevel: .error
        )

        tonKit.sync()
        tonKit.startListener()

        _tonKit = tonKit
        currentAccount = account

        subscribe(tonKit: tonKit, account: account)

        return tonKit
    }

    private func subscribe(tonKit: TonKit.Kit, account: WalletCore.Account) {
        let restoreState = restoreStateManager.restoreState(account: account, blockchainType: .ton)

        // print("RESTORE STATE: shouldRestore: \(restoreState.shouldRestore), initialRestored: \(restoreState.initialRestored)")

        if restoreState.shouldRestore || account.watchAccount, !restoreState.initialRestored {
            jettonBalanceCancellable = tonKit.jettonBalanceMapPublisher
                .sink { [weak self, restoreStateManager] in
                    self?.handle(jettons: $0.values.map(\.jetton), account: account)

                    restoreStateManager.setInitialRestored(account: account, blockchainType: .ton)

                    self?.jettonBalanceCancellable?.cancel()
                    self?.jettonBalanceCancellable = nil
                }
        }

        let address = tonKit.receiveAddress

        eventCancellable = tonKit.eventPublisher(tagQuery: .init())
            .sink { [weak self] in self?.handle(events: $0.events, initial: $0.initial, address: address, account: account) }
    }

    private func handle(events: [Event], initial: Bool, address: TonSwift.Address, account: WalletCore.Account) {
        guard !initial else {
            // print("ignore initial events: \(events.count)")
            return
        }

        // print("HANDLE EVENTS: \(events.count)")

        var jettons = Set<Jetton>()

        for event in events {
            for action in event.actions {
                switch action.type {
                case let .jettonTransfer(action):
                    if action.recipient?.address == address {
                        jettons.insert(action.jetton)
                    }
                case let .jettonMint(action):
                    if action.recipient.address == address {
                        jettons.insert(action.jetton)
                    }
                case let .jettonSwap(action):
                    if let jetton = action.jettonMasterIn {
                        jettons.insert(jetton)
                    }
                default: ()
                }
            }
        }

        handle(jettons: Array(jettons), account: account)
    }

    private func handle(jettons: [Jetton], account: WalletCore.Account) {
        // print("HANDLE JETTONS: \(jettons.map { $0.name })")

        guard autoEnableTokensOnReceive, !jettons.isEmpty else {
            return
        }

        let existingWallets = walletManager.activeWallets
        let existingTokenTypeIds = existingWallets.map(\.token.type.id)
        let newJettons = jettons.filter { !existingTokenTypeIds.contains($0.tokenType.id) }

        // print("new jettons: \(newJettons.map { $0.name })")

        guard !newJettons.isEmpty else {
            return
        }

        let enabledWallets = newJettons.map { jetton in
            EnabledWallet(
                tokenQueryId: TokenQuery(blockchainType: .ton, tokenType: jetton.tokenType).id,
                accountId: account.id,
                coinName: jetton.name,
                coinCode: jetton.symbol,
                coinImage: jetton.image,
                tokenDecimals: jetton.decimals
            )
        }

        walletManager.save(enabledWallets: enabledWallets)
    }
}

extension TonKitManager {
    var tonKit: TonKit.Kit? {
        queue.sync { _tonKit }
    }

    func tonKit(account: WalletCore.Account) throws -> TonKit.Kit {
        try queue.sync { try _tonKit(account: account) }
    }
}

extension TonKitManager {
    static var network: TonKit.Network {
        .mainNet
    }

    static var isTestNet: Bool {
        switch network {
        case .mainNet: return false
        case .testNet: return true
        }
    }

    static func contract(publicKey: Data) -> WalletContract {
        WalletV4R2(publicKey: publicKey)
    }
}

extension TonKitManager {
    /// The key the account signs with and its stored public key. Throws for an account that cannot sign on TON, and when the
    /// public key is not stored yet.
    func signingKey(account: WalletCore.Account) throws -> SigningKey {
        guard let key = TonKeyRefs.key(accountType: account.type) else {
            throw AdapterError.unsupportedAccount
        }

        return try signingKeyProvider(account, key)
    }

    /// The wallet contract of the stored public key; the secret is not read.
    func contract(account: WalletCore.Account) throws -> WalletContract {
        try Self.contract(publicKey: signingKey(account: account).publicKey)
    }

    /// The address of an account that can sign on TON.
    func address(account: WalletCore.Account) throws -> String {
        try contract(account: account).address().toString(testOnly: Self.isTestNet, bounceable: false)
    }

    func signer(account: WalletCore.Account) throws -> TonSignerAdapter {
        try TonSignerAdapter(signingKey: signingKey(account: account), purpose: .transaction)
    }
}

extension Jetton {
    var tokenType: TokenType {
        .jetton(address: address.toString(testOnly: TonKitManager.isTestNet, bounceable: true))
    }
}
