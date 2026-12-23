import Combine
import Foundation
import MarketKit
import RxSwift
import WalletCore
import ZODLSwiftWalletSDK

/// Shields the transparent balance so a send or swap can spend it (Android `ActionShield`), and waits out a
/// shielding or confirming private funds. The step lasts until the shielded funds are spendable, not just until
/// the shielding is broadcast.
class ZcashShieldStepHandler: SpendStepHandler {
    override class func instance(wallet: Wallet, purpose: SpendStepPurpose) -> ISpendStepHandler? {
        guard wallet.token.blockchainType == .zcash, wallet.token.type == .native,
              let adapter = ZcashPlugin.shared.adapterManager.adapter(for: wallet) as? ZcashAdapter
        else {
            return nil
        }

        return ZcashShieldStepHandler(token: wallet.token, adapter: adapter, purpose: purpose)
    }

    private let token: Token
    private let adapter: ZcashAdapter
    private let purpose: SpendStepPurpose

    // sync runs only on this queue so two refreshes never interleave; the lock guards the snapshot because
    // the forms read it from the main thread
    private let syncQueue = DispatchQueue(label: "\(ZcashPlugin.shared.appLabel).zcash-shield-step-handler", qos: .userInitiated)
    private let stateLock = NSLock()
    private var _snapshot = Snapshot(balance: .empty(id: ""), shieldingProgress: nil, heldOutput: 0)

    private let updatedSubject = PassthroughSubject<Void, Never>()

    private let disposeBag = DisposeBag()

    init(token: Token, adapter: ZcashAdapter, purpose: SpendStepPurpose) {
        self.token = token
        self.adapter = adapter
        self.purpose = purpose

        super.init()

        let scheduler = SerialDispatchQueueScheduler(queue: syncQueue, internalSerialQueueName: "\(ZcashPlugin.shared.appLabel).zcash-shield-step-handler-rx")

        adapter.balanceDataUpdatedObservable
            .observeOn(scheduler)
            .subscribe { [weak self] _ in self?.sync() }
            .disposed(by: disposeBag)

        adapter.lastBlockUpdatedObservable
            .observeOn(scheduler)
            .subscribe { [weak self] _ in self?.sync() }
            .disposed(by: disposeBag)

        adapter.transactionsObservable(token: nil, filter: .all, address: nil)
            .observeOn(scheduler)
            .subscribe { [weak self] _ in self?.sync() }
            .disposed(by: disposeBag)

        syncQueue.sync { sync() }
    }

    /// Runs on syncQueue only: the pool scans its whole set for the latest transactions.
    private func sync() {
        let lastBlockHeight = adapter.lastBlockInfo?.height ?? 0
        let threshold = ZcashSDK.defaultRewindDistance

        let shieldingProgress: Double?
        if adapter.sentShieldingPending {
            shieldingProgress = 0
        } else if let latest = adapter.latestOwnTransaction(lastBlockHeight: lastBlockHeight), latest.shieldDirection == .shield {
            shieldingProgress = ZcashShieldHelper.progress(minedHeight: latest.minedHeight, failed: latest.failed, lastBlockHeight: lastBlockHeight, confirmationsThreshold: threshold)
        } else {
            shieldingProgress = nil
        }

        var heldOutput: Decimal = 0
        if let shielding = adapter.latestShielding(lastBlockHeight: lastBlockHeight), ZcashShieldHelper.isHeld(minedHeight: shielding.minedHeight, lastBlockHeight: lastBlockHeight) {
            heldOutput = shielding.value.decimalValue.decimalValue
        }

        let snapshot = Snapshot(balance: adapter.zCashBalanceData, shieldingProgress: shieldingProgress, heldOutput: heldOutput)
        stateLock.withLock { _snapshot = snapshot }

        updatedSubject.send()
    }

    private var snapshot: Snapshot {
        stateLock.withLock { _snapshot }
    }

    private func title(step: ZcashShieldHelper.Step) -> String {
        switch step {
        case .shield:
            switch purpose {
            case .send: return String(localized: "send.shield_coin \(token.coin.code)", bundle: .module)
            case .swap: return String(localized: "swap.shield_coin \(token.coin.code)", bundle: .module)
            }
        case .shielding:
            return String(localized: "zcash.shielding", bundle: .module)
        case .confirming:
            return String(localized: "balance.confirming", bundle: .module)
        }
    }
}

extension ZcashShieldStepHandler: ISpendStepHandler {
    var blockchainType: BlockchainType? {
        token.blockchainType
    }

    func step(amount: Decimal) -> SpendStep? {
        let snapshot = snapshot
        let balance = snapshot.balance

        let step = ZcashShieldHelper.step(
            amount: amount,
            available: balance.available,
            full: balance.full,
            transparent: balance.transparent,
            threshold: ZcashAdapter.minimalThreshold,
            shieldingProgress: snapshot.shieldingProgress,
            heldOutput: snapshot.heldOutput,
            publicSpendable: max(0, balance.quantumSafeSpendable)
        )

        switch step {
        case nil: return nil
        case .shield: return .required(title: title(step: .shield))
        case let .shielding(progress): return .pending(title: title(step: .shielding(progress: progress)), progress: progress)
        case .confirming: return .pending(title: title(step: .confirming), progress: nil)
        }
    }

    /// The host's `SpendStepUI` supplies the shield screen.
    var hasBuiltInView: Bool {
        false
    }

    var updatedPublisher: AnyPublisher<Void, Never> {
        updatedSubject.eraseToAnyPublisher()
    }
}

extension ZcashShieldStepHandler {
    /// The shielding of the transparent balance; its send data is read from the handler when it is accessed.
    var shieldStep: ZcashShieldStep {
        ZcashShieldStep(
            makeSendData: { [weak self] in
                guard let self else {
                    // the handler is gone: an empty shielding (no amount, no recipient)
                    return ZcashPlugin.shieldSendData(amount: 0, address: nil)
                }

                return ZcashPlugin.shieldSendData(amount: snapshot.balance.transparent, address: adapter.uAddress?.stringEncoded)
            },
            refresh: { [weak self] done in
                guard let self else {
                    done()
                    return
                }

                // the sent shielding is only a flag until the pool has its record: refresh the snapshot before the form
                // re-reads the step, or it offers the shielding again until the next pool event
                syncQueue.async {
                    self.sync()
                    done()
                }
            }
        )
    }
}

extension ZcashShieldStepHandler {
    private struct Snapshot {
        let balance: ZcashBalanceData
        /// Confirmations of the wallet's own shielding in flight over the threshold; nil when none.
        let shieldingProgress: Double?
        /// The output of the newest mined shielding while a proposal does not spend it yet.
        let heldOutput: Decimal
    }
}
