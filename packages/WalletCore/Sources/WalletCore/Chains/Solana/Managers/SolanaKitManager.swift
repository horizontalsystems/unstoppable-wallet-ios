import Combine
import Foundation
import HdWalletKit
import MarketKit
import RxSwift
import SolanaKit

class SolanaKitManager {
    private let rpcSourceManager: SolanaRpcSourceManager
    private let restoreStateManager: RestoreStateManager
    private let marketKit: MarketKit.Kit
    private let walletManager: WalletManager
    private let autoEnableTokensOnReceive: Bool

    private var tokenAccountCancellable: AnyCancellable?
    private let rpcSourceDisposeBag = DisposeBag()

    private weak var _solanaKit: SolanaKit.Kit?
    private var currentAccount: Account?

    private let queue: DispatchQueue
    private let kitStoppedSubject = PassthroughSubject<Void, Never>()

    init(
        rpcSourceManager: SolanaRpcSourceManager, restoreStateManager: RestoreStateManager, marketKit: MarketKit.Kit, walletManager: WalletManager, appLabel: String,
        autoEnableTokensOnReceive: Bool
    ) {
        self.rpcSourceManager = rpcSourceManager
        self.restoreStateManager = restoreStateManager
        self.marketKit = marketKit
        self.walletManager = walletManager
        self.autoEnableTokensOnReceive = autoEnableTokensOnReceive
        queue = DispatchQueue(label: "\(appLabel).solana-kit-manager", qos: .userInitiated)

        rpcSourceManager.rpcSourceObservable
            .observeOn(SerialDispatchQueueScheduler(qos: .userInitiated))
            .subscribe(onNext: { [weak self] in
                self?.handleRpcSourceUpdate()
            })
            .disposed(by: rpcSourceDisposeBag)
    }

    private func handleRpcSourceUpdate() {
        queue.async { [weak self] in
            guard let self else { return }
            _solanaKit = nil
            currentAccount = nil
            tokenAccountCancellable?.cancel()
            tokenAccountCancellable = nil
            kitStoppedSubject.send(())
        }
    }

    private func _solanaKit(account: Account) throws -> SolanaKit.Kit {
        if let _solanaKit, let currentAccount, currentAccount == account {
            return _solanaKit
        }

        let addressString = try Self.address(accountType: account.type)

        let kit = try SolanaKit.Kit.instance(
            address: addressString,
            rpcSource: rpcSourceManager.rpcSource,
            auth: nil,
            walletId: account.id,
            minLogLevel: .error
        )

        kit.start()

        _solanaKit = kit
        currentAccount = account

        subscribe(solanaKit: kit, account: account)

        return kit
    }

    private func subscribe(solanaKit: SolanaKit.Kit, account: Account) {
        tokenAccountCancellable = solanaKit.fungibleTokenAccountsPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self, restoreStateManager] tokenAccounts in
                let restoreState = restoreStateManager.restoreState(account: account, blockchainType: .solana)

                restoreStateManager.setInitialRestored(account: account, blockchainType: .solana)

                if !restoreState.initialRestored, !restoreState.shouldRestore, !account.watchAccount {
                    return
                }

                // The publisher replays its storage-seeded snapshot on subscribe; on a fresh restore
                // that is empty and must not consume the one-shot pass — wait for the first real one
                // (the THORChain restore pass waits the same way).
                guard !tokenAccounts.isEmpty else {
                    return
                }

                self?.handle(tokenAccounts: tokenAccounts, account: account)

                self?.tokenAccountCancellable?.cancel()
                self?.tokenAccountCancellable = nil
            }
    }

    private func handle(tokenAccounts: [FullTokenAccount], account: Account) {
        guard autoEnableTokensOnReceive, !tokenAccounts.isEmpty else {
            return
        }

        let existingWallets = walletManager.activeWallets
        let existingTokenTypeIds = existingWallets.map(\.token.type.id)
        // Empty token accounts (closed positions, dust airdrops) are not worth a wallet row;
        // the EVM and THORChain restore passes filter by balance the same way.
        let newTokenAccounts = tokenAccounts.filter { fullAccount in
            let tokenType = TokenType.spl(address: fullAccount.tokenAccount.mintAddress)
            return !existingTokenTypeIds.contains(tokenType.id) && SplAdapter.balance(fullAccount: fullAccount) > 0
        }

        guard !newTokenAccounts.isEmpty else {
            return
        }

        let enabledWallets = newTokenAccounts.map { fullAccount in
            EnabledWallet(
                tokenQueryId: TokenQuery(blockchainType: .solana, tokenType: .spl(address: fullAccount.tokenAccount.mintAddress)).id,
                accountId: account.id,
                coinName: fullAccount.mintAccount.name,
                coinCode: fullAccount.mintAccount.symbol,
                tokenDecimals: fullAccount.mintAccount.decimals
            )
        }

        walletManager.save(enabledWallets: enabledWallets)
    }
}

extension SolanaKitManager {
    var solanaKit: SolanaKit.Kit? {
        queue.sync { _solanaKit }
    }

    func solanaKit(account: Account) throws -> SolanaKit.Kit {
        try queue.sync { try _solanaKit(account: account) }
    }

    var kitStoppedPublisher: AnyPublisher<Void, Never> {
        kitStoppedSubject.eraseToAnyPublisher()
    }
}

extension SolanaKitManager {
    static func address(accountType: AccountType) throws -> String {
        switch accountType {
        case .mnemonic:
            guard let seed = accountType.mnemonicSeed else {
                throw AdapterError.unsupportedAccount
            }
            return try SolanaKit.Signer.address(seed: seed).base58
        case let .solanaAddress(address):
            return address
        default:
            throw AdapterError.unsupportedAccount
        }
    }

    static func signer(accountType: AccountType) throws -> SolanaKit.Signer {
        guard let seed = accountType.mnemonicSeed else {
            throw AdapterError.unsupportedAccount
        }
        return try SolanaKit.Signer.instance(seed: seed)
    }
}
