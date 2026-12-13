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
    private let nftMetadataSyncer: NftMetadataSyncer
    private let tonKitManager: TonKitManager
    private let stellarKitManager: StellarKitManager
    private let solanaKitManager: SolanaKitManager
    private let xrpKitManager: XrpKitManager
    private let nearKitManager: NearKitManager
    private let swapHistoryManager: SwapHistoryManager
    private let moneroNodeManager: MoneroNodeManager
    private let zcashNodeAutoSelector: NodeAutoSelector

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
         nftMetadataSyncer: NftMetadataSyncer, tonKitManager: TonKitManager,
         stellarKitManager: StellarKitManager, solanaKitManager: SolanaKitManager, xrpKitManager: XrpKitManager, nearKitManager: NearKitManager,
         swapHistoryManager: SwapHistoryManager, moneroNodeManager: MoneroNodeManager, zcashNodeAutoSelector: NodeAutoSelector)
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
        self.nftMetadataSyncer = nftMetadataSyncer
        self.tonKitManager = tonKitManager
        self.stellarKitManager = stellarKitManager
        self.solanaKitManager = solanaKitManager
        self.xrpKitManager = xrpKitManager
        self.nearKitManager = nearKitManager
        self.swapHistoryManager = swapHistoryManager
        self.moneroNodeManager = moneroNodeManager
        self.zcashNodeAutoSelector = zcashNodeAutoSelector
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

        if moneroNodeManager.isResolvingFastestNode {
            Task { [moneroNodeManager, adapterManager] in
                await moneroNodeManager.autoSelectFastestNodeOnStartup()
                adapterManager.initMissingAdapters()
            }
        }

        // Fire-and-forget, no adapter deferral: the adapter starts on the stored node and the
        // probe switches it in place only when a faster node wins. Gated on a ZEC wallet existing.
        if walletManager.activeWallets.contains(where: { $0.token.blockchainType == .zcash }) {
            Task { [zcashNodeAutoSelector] in
                await zcashNodeAutoSelector.autoSelectFastestNodeOnStartup()
            }
            Task {
                await Core.shared.zcashNodeManager.refreshNu8ActivationHeight()
            }
        }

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
        didBecomeActiveSubject.send()
        isActiveSubject.send(true)
        didBecomeActiveSubjectOld.onNext(())

        coverManager.didBecomeActive()
        rateAppManager.onBecomeActive()
        logRecordManager.onBecomeActive()
    }

    func didEnterBackground() {
        didEnterBackgroundSubject.send()

        lockManager.didEnterBackground()
        balanceHiddenManager.didEnterBackground()

        tonKitManager.tonKit?.stopListener()
        stellarKitManager.stellarKit?.stopListener()
        solanaKitManager.solanaKit?.pause()
        xrpKitManager.xrpKit?.pause()
        nearKitManager.nearKit?.pause()
    }

    func willEnterForeground() {
        willEnterForegroundSubject.send()
        willEnterForegroundSubjectOld.onNext(())

        coverManager.willEnterForeground()
        passcodeLockManager.handleForeground()
        lockManager.willEnterForeground()
        adapterManager.refresh()

        statManager.sendStats()

        nftMetadataSyncer.sync()

        tonKitManager.tonKit?.startListener()
        stellarKitManager.stellarKit?.startListener()
        solanaKitManager.solanaKit?.resume()
        solanaKitManager.solanaKit?.refresh()
        xrpKitManager.xrpKit?.resume()
        xrpKitManager.xrpKit?.refresh()
        nearKitManager.nearKit?.resume()
        nearKitManager.nearKit?.refresh()

        AppStateManager.instance.syncIfRequired()

        widgetRefresher?.refreshAll()
    }

    func didReceive(url: URL) {
        deeplinkStorage.deepLinkUrl = url
    }
}

extension AppManager {
    var didBecomeActivePublisher: AnyPublisher<Void, Never> {
        didBecomeActiveSubject.eraseToAnyPublisher()
    }

    var willResignActivePublisher: AnyPublisher<Void, Never> {
        willResignActiveSubject.eraseToAnyPublisher()
    }

    var didEnterBackgroundPublisher: AnyPublisher<Void, Never> {
        didEnterBackgroundSubject.eraseToAnyPublisher()
    }

    var willEnterForegroundPublisher: AnyPublisher<Void, Never> {
        willEnterForegroundSubject.eraseToAnyPublisher()
    }

    var isActive: Bool {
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
