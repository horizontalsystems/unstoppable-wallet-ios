import Combine
import Foundation
import HsExtensions
import SwiftUI

public class LockManager {
    private let lastExitDateKey = "last_exit_date_key"
    private let autoLockPeriodKey = "auto-lock-period"

    private let passcodeManager: PasscodeManager
    private let lockoutManager: LockoutManager
    private let keychainManager: KeychainManager
    private let userDefaultsStorage: UserDefaultsStorage
    private var cancellables = Set<AnyCancellable>()

    @DistinctPublished private(set) var isLocked: Bool

    /// The PIN, or the lockout counters of a set PIN, could not be read, or the first-launch keychain wipe is still
    /// pending. The app is then kept closed and no PIN entry is offered. Kept in sync with its four inputs
    @DistinctPublished private(set) var isSecureStateUnreadable: Bool

    /// Called before the first lock decision for a scene, so secure state can be re-read first
    var onPrepareScene: (() -> Void)?

    public var windowScene: UIWindowScene? {
        didSet {
            if windowScene != nil {
                onPrepareScene?()
            }

            lock()
        }
    }

    private var window: UIWindow?

    var autoLockPeriod: AutoLockPeriod {
        didSet {
            userDefaultsStorage.set(value: autoLockPeriod.rawValue, for: autoLockPeriodKey)
        }
    }

    init(passcodeManager: PasscodeManager, lockoutManager: LockoutManager, keychainManager: KeychainManager, userDefaultsStorage: UserDefaultsStorage) {
        self.passcodeManager = passcodeManager
        self.lockoutManager = lockoutManager
        self.keychainManager = keychainManager
        self.userDefaultsStorage = userDefaultsStorage

        let isSecureStateUnreadable = Self.resolveSecureStateUnreadable(passcodeManager: passcodeManager, lockoutManager: lockoutManager, keychainManager: keychainManager)
        self.isSecureStateUnreadable = isSecureStateUnreadable
        isLocked = passcodeManager.isPasscodeSet || isSecureStateUnreadable
        let autoLockPeriodRaw: String? = userDefaultsStorage.value(for: autoLockPeriodKey)
        autoLockPeriod = autoLockPeriodRaw.flatMap { AutoLockPeriod(rawValue: $0) } ?? .minute1

        // every input of `isSecureStateUnreadable`: the value is never stale, whoever changes an input
        Publishers.MergeMany(
            passcodeManager.$isPasscodeSet.map { _ in () }.eraseToAnyPublisher(),
            passcodeManager.$isPasscodeUnreadable.map { _ in () }.eraseToAnyPublisher(),
            lockoutManager.$isLockoutUnreadable.map { _ in () }.eraseToAnyPublisher(),
            keychainManager.$isClearPending.map { _ in () }.eraseToAnyPublisher()
        )
        .sink { [weak self] in self?.syncSecureState() }
        .store(in: &cancellables)
    }

    /// A missing PIN with unreadable counters is not unreadable: no PIN is set, so the counters are not needed
    private static func resolveSecureStateUnreadable(passcodeManager: PasscodeManager, lockoutManager: LockoutManager, keychainManager: KeychainManager) -> Bool {
        keychainManager.isClearPending
            || passcodeManager.isPasscodeUnreadable
            || (passcodeManager.isPasscodeSet && lockoutManager.isLockoutUnreadable)
    }
}

extension LockManager {
    func didEnterBackground() {
        guard !isLocked else {
            return
        }

        userDefaultsStorage.set(value: Date().timeIntervalSince1970, for: lastExitDateKey)
    }

    func willEnterForeground() {
        guard !isLocked else {
            return
        }

        let exitTimestamp: TimeInterval = userDefaultsStorage.value(for: lastExitDateKey) ?? 0
        let now = Date().timeIntervalSince1970

        guard now - exitTimestamp > autoLockPeriod.period else {
            return
        }

        lock()
    }

    /// Recomputes `isSecureStateUnreadable`. Turning unreadable closes the app at once (and takes away any PIN entry);
    /// turning readable opens nothing by itself: that is `handleSecureStorageRestored()`, called by whoever restored it
    func syncSecureState() {
        isSecureStateUnreadable = Self.resolveSecureStateUnreadable(passcodeManager: passcodeManager, lockoutManager: lockoutManager, keychainManager: keychainManager)

        if isSecureStateUnreadable {
            isLocked = true
            window = nil
        }
    }

    /// Called once `isSecureStateUnreadable` has turned false
    func handleSecureStorageRestored() {
        if passcodeManager.isPasscodeSet {
            lock()
        } else {
            unlock()
        }
    }

    /// Called after the first-launch keychain wipe and the re-read of the PIN and counters that follows it:
    /// with no PIN left the app opens, with a PIN it locks
    func handleKeychainCleared() {
        syncSecureState()

        if !isSecureStateUnreadable {
            handleSecureStorageRestored()
        }
    }

    private func lock() {
        guard passcodeManager.isPasscodeSet || isSecureStateUnreadable else {
            return
        }

        isLocked = true

        // no PIN entry while the PIN or its counters are unknown: AppView shows the closed screen instead
        guard !isSecureStateUnreadable, let windowScene, window == nil else {
            return
        }

        // The focused field stays first responder under the lock window and iOS restores
        // its keyboard on return from background: resign before covering the app.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        let window = UIWindow(windowScene: windowScene)
        window.windowLevel = UIWindow.Level.alert - 1
        window.isHidden = false

        let hostingController = UIHostingController(rootView: AppUnlockView())
        window.rootViewController = hostingController

        self.window = window
    }

    func unlock() {
        // never open the app while the PIN or its counters are unknown
        guard !isSecureStateUnreadable else {
            return
        }

        isLocked = false

        guard window != nil else {
            return
        }

        UIView.animate(withDuration: 0.15, animations: {
            self.window?.alpha = 0
        }) { _ in
            self.window = nil
        }
    }
}
