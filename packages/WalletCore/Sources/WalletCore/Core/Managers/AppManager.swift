import Combine
import Foundation
import RxSwift
import UIKit

public class AppManager {
    private let widgetRefresher: IWidgetRefresher?
    private let accountManager: AccountManager
    private let walletManager: WalletManager
    private let adapterManager: AdapterManager
    private let lockManager: LockManager
    private let keychainManager: KeychainManager
    private let passcodeLockManager: PasscodeLockManager
    private let coverManager: CoverManager
    private let kitCleaner: KitCleaner
    private let appVersionManager: AppVersionManager
    private let rateAppManager: RateAppManager
    private let logRecordManager: LogRecordManager
    private let deeplinkStorage: DeeplinkStorage
    private let evmLabelManager: EvmLabelManager
    private let balanceHiddenManager: BalanceHiddenManager
    private let statManager: StatManager
    private let registry: BlockchainRegistry
    private let swapHistoryManager: SwapHistoryManager
    private let secureStorageRecoveryManager: SecureStorageRecoveryManager

    private let didBecomeActiveSubjectOld = PublishSubject<Void>()
    private let willEnterForegroundSubjectOld = PublishSubject<Void>()

    private let didBecomeActiveSubject = PassthroughSubject<Void, Never>()
    private let willResignActiveSubject = PassthroughSubject<Void, Never>()
    private let didEnterBackgroundSubject = PassthroughSubject<Void, Never>()
    private let willEnterForegroundSubject = PassthroughSubject<Void, Never>()
    private let isActiveSubject = CurrentValueSubject<Bool, Never>(false)

    init(widgetRefresher: IWidgetRefresher?, accountManager: AccountManager, walletManager: WalletManager, adapterManager: AdapterManager, lockManager: LockManager,
         keychainManager: KeychainManager, passcodeLockManager: PasscodeLockManager,
         kitCleaner: KitCleaner, coverManager: CoverManager,
         appVersionManager: AppVersionManager, rateAppManager: RateAppManager,
         logRecordManager: LogRecordManager, deeplinkStorage: DeeplinkStorage,
         evmLabelManager: EvmLabelManager, balanceHiddenManager: BalanceHiddenManager, statManager: StatManager,
         registry: BlockchainRegistry,
         swapHistoryManager: SwapHistoryManager,
         secureStorageRecoveryManager: SecureStorageRecoveryManager)
    {
        self.widgetRefresher = widgetRefresher
        self.accountManager = accountManager
        self.walletManager = walletManager
        self.adapterManager = adapterManager
        self.lockManager = lockManager
        self.keychainManager = keychainManager
        self.passcodeLockManager = passcodeLockManager
        self.kitCleaner = kitCleaner
        self.coverManager = coverManager
        self.appVersionManager = appVersionManager
        self.rateAppManager = rateAppManager
        self.logRecordManager = logRecordManager
        self.deeplinkStorage = deeplinkStorage
        self.evmLabelManager = evmLabelManager
        self.balanceHiddenManager = balanceHiddenManager
        self.statManager = statManager
        self.registry = registry
        self.swapHistoryManager = swapHistoryManager
        self.secureStorageRecoveryManager = secureStorageRecoveryManager
    }

    private var walletStartupPending = true
    private var walletForegroundDeferred = false
    private var inBackground = false

    private func resumeWalletForegroundIfNeeded(activation: Bool = false) {
        guard !inBackground, !PasscodeLockManager.invalidationPending else { return }
        guard walletForegroundDeferred else {
            if activation {
                startWalletsIfNeeded()
            }
            return
        }
        walletForegroundDeferred = false
        startWalletsIfNeeded()
        adapterManager.refresh()
        registry.lifecycleCapabilities.forEach { $0.willEnterForeground() }
    }

    private func startWalletsIfNeeded() {
        guard walletStartupPending, !PasscodeLockManager.invalidationPending else { return }
        walletStartupPending = false
        accountManager.handleLaunch()
        walletManager.preloadWallets()
        kitCleaner.clear()
        swapHistoryManager.sync()
        registry.lifecycleCapabilities.forEach { $0.didFinishLaunching() }
    }

    private func warmUp() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = UIImage.qrCodeImage(qrCodeString: "", size: .margin48)
        }
    }
}

public extension AppManager {
    func didFinishLaunching() {
        warmUp()

        keychainManager.handleLaunch()
        startWalletsIfNeeded()
        rateAppManager.onLaunch()

        evmLabelManager.sync()

        statManager.sendStats()
    }

    func willResignActive() {
        willResignActiveSubject.send()
        isActiveSubject.send(false)

        coverManager.willResignActive()
        rateAppManager.onResignActive()
    }

    func didBecomeActive() {
        passcodeLockManager.handleActivation { [weak self] in
            self?.resumeWalletForegroundIfNeeded(activation: true)
        }
        secureStorageRecoveryManager.recoverIfNeeded(waitUpTo: 0)

        didBecomeActiveSubject.send()
        isActiveSubject.send(true)
        didBecomeActiveSubjectOld.onNext(())

        coverManager.didBecomeActive()
        rateAppManager.onBecomeActive()
        logRecordManager.onBecomeActive()
    }

    func didEnterBackground() {
        inBackground = true
        walletForegroundDeferred = false
        secureStorageRecoveryManager.resetWaitBudget()
        didEnterBackgroundSubject.send()

        lockManager.didEnterBackground()
        balanceHiddenManager.didEnterBackground()

        registry.lifecycleCapabilities.forEach { $0.didEnterBackground() }
    }

    func willEnterForeground() {
        inBackground = false
        // Suspend wallets before recovery can publish newly readable accounts.
        // A drain can span multiple foreground visits. Only defer work still
        // pending after handleForeground returns so inline recovery runs once.
        walletForegroundDeferred = false
        passcodeLockManager.handleForeground { [weak self] in
            self?.resumeWalletForegroundIfNeeded()
        }
        walletForegroundDeferred = PasscodeLockManager.invalidationPending
        secureStorageRecoveryManager.recoverIfNeeded(waitUpTo: SecureStorageRecoveryManager.foregroundWait)
        startWalletsIfNeeded()
        willEnterForegroundSubject.send()
        willEnterForegroundSubjectOld.onNext(())

        coverManager.willEnterForeground()
        lockManager.willEnterForeground()
        if !walletForegroundDeferred {
            adapterManager.refresh()
        }

        statManager.sendStats()

        if !walletForegroundDeferred {
            registry.lifecycleCapabilities.forEach { $0.willEnterForeground() }
        }

        AppStateManager.instance.syncIfRequired()

        widgetRefresher?.refreshAll()
    }

    func didReceive(url: URL) {
        deeplinkStorage.deepLinkUrl = url
    }
}

extension AppManager {
    public var didBecomeActivePublisher: AnyPublisher<Void, Never> {
        didBecomeActiveSubject.eraseToAnyPublisher()
    }

    var willResignActivePublisher: AnyPublisher<Void, Never> {
        willResignActiveSubject.eraseToAnyPublisher()
    }

    public var didEnterBackgroundPublisher: AnyPublisher<Void, Never> {
        didEnterBackgroundSubject.eraseToAnyPublisher()
    }

    var willEnterForegroundPublisher: AnyPublisher<Void, Never> {
        willEnterForegroundSubject.eraseToAnyPublisher()
    }

    public var isActive: Bool {
        isActiveSubject.value
    }

    var isActivePublisher: AnyPublisher<Bool, Never> {
        isActiveSubject.eraseToAnyPublisher()
    }
}

extension AppManager: IAppManager {
    var didBecomeActiveObservable: Observable<Void> {
        didBecomeActiveSubjectOld.asObservable()
    }

    var willEnterForegroundObservable: Observable<Void> {
        willEnterForegroundSubjectOld.asObservable()
    }
}
