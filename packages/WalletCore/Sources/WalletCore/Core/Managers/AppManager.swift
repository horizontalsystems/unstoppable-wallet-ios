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
        accountManager.handleLaunch()
        walletManager.preloadWallets()
        kitCleaner.clear()
        swapHistoryManager.sync()

        rateAppManager.onLaunch()

        registry.lifecycleCapabilities.forEach { $0.didFinishLaunching() }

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
        secureStorageRecoveryManager.recoverIfNeeded(waitUpTo: 0)

        didBecomeActiveSubject.send()
        isActiveSubject.send(true)
        didBecomeActiveSubjectOld.onNext(())

        coverManager.didBecomeActive()
        rateAppManager.onBecomeActive()
        logRecordManager.onBecomeActive()
    }

    func didEnterBackground() {
        secureStorageRecoveryManager.resetWaitBudget()
        didEnterBackgroundSubject.send()

        lockManager.didEnterBackground()
        balanceHiddenManager.didEnterBackground()

        registry.lifecycleCapabilities.forEach { $0.didEnterBackground() }
    }

    func willEnterForeground() {
        // first: re-read keychain state missed while the device was locked, before any lock decision
        secureStorageRecoveryManager.recoverIfNeeded(waitUpTo: SecureStorageRecoveryManager.foregroundWait)

        willEnterForegroundSubject.send()
        willEnterForegroundSubjectOld.onNext(())

        coverManager.willEnterForeground()
        passcodeLockManager.handleForeground()
        lockManager.willEnterForeground()
        adapterManager.refresh()

        statManager.sendStats()

        registry.lifecycleCapabilities.forEach { $0.willEnterForeground() }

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
