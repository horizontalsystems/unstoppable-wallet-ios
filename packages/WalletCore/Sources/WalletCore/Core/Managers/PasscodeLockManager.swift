import HsExtensions
import KeychainAccess
import LocalAuthentication
import Security

public class PasscodeLockManager {
    private let accountManager: AccountManager
    private let walletManager: WalletManager

    private static let invalidation = DevicePasscodeInvalidation(marker: KeychainInvalidationMarker())

    static var invalidationPending: Bool {
        invalidation.pending
    }

    @DistinctPublished private(set) var state: PasscodeLockState = .unknown

    public init(accountManager: AccountManager, walletManager: WalletManager) {
        self.accountManager = accountManager
        self.walletManager = walletManager

        refresh()
    }

    private func refresh(activation: Bool = false, onRecovery: (() -> Void)? = nil) {
        let observed = resolveState()
        let invalidation = Self.invalidation
        let wasPending = invalidation.pending
        let action = invalidation.begin(passcodeMissing: observed == .passcodeNotSet, activation: activation)
        switch action {
        case .busy:
            return
        case .ready:
            state = observed
            if wasPending {
                accountManager.syncDevicePasscodeState()
                onRecovery?()
            }
        case .suspend, .clear:
            // a missing passcode stays reported as such while the stores are cleared: every foreground
            // without a passcode clears them again, and the screen must not change in between
            state = observed == .passcodeNotSet ? .passcodeNotSet : .unknown
            accountManager.syncDevicePasscodeState()
            walletManager.invalidateWallets(accountId: nil) { [weak self] in
                guard let self else { return }
                let result = invalidation.finish {
                    try self.accountManager.clear()
                    try self.walletManager.clearWallets()
                }
                switch result {
                case .recovered:
                    accountManager.syncDevicePasscodeState()
                    state = resolveState()
                    onRecovery?()
                case .retry:
                    refresh(activation: true, onRecovery: onRecovery)
                case .blocked:
                    break
                }
            }
        }
    }

    private func resolveState() -> PasscodeLockState {
        var error: NSError?

        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            return .passcodeSet
        }

        if let error = error as? LAError {
            switch error.code {
            case LAError.passcodeNotSet: return .passcodeNotSet
            default: ()
            }
        }

        return .unknown
    }
}

extension PasscodeLockManager {
    func handleActivation(onRecovery: @escaping () -> Void) {
        guard Self.invalidationPending else { return }
        refresh(activation: true, onRecovery: onRecovery)
    }

    func handleForeground(onRecovery: @escaping () -> Void) {
        refresh(onRecovery: onRecovery)
    }
}

protocol InvalidationMarker {
    func exists() throws -> Bool
    func record() throws
    func remove() throws
}

/// Separate from the service cleared on first launch. This marker must survive
/// removal of the device passcode but must never migrate to another device.
private struct KeychainInvalidationMarker: InvalidationMarker {
    private let keychain = Keychain(service: "io.horizontalsystems.bank.device-invalidation")
        .synchronizable(false)
        .accessibility(.afterFirstUnlockThisDeviceOnly)
    private let key = "pending"
    private let value = Data([1])

    func exists() throws -> Bool {
        let item = try keychain.get(key, ignoringAttributeSynchronizable: false) { $0 }
        guard let item else { return false }
        guard item.data == value, item.accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return true
    }

    func record() throws {
        try keychain.set(value, key: key, ignoringAttributeSynchronizable: false)
    }

    func remove() throws {
        try keychain.remove(key, ignoringAttributeSynchronizable: false)
    }
}

/// Lifecycle transitions run on the main thread. Account writers share the
/// write boundary, while background readers only consult the cached gate.
final class DevicePasscodeInvalidation {
    enum Action { case ready, busy, suspend, clear }
    enum Completion { case recovered, retry, blocked }

    private let marker: InvalidationMarker
    private let lock = NSLock()
    private var gated: Bool
    private var unrecordedAbsence = false
    private var draining: Action?
    private var retryRequested = false
    private var activationAttempt = false

    init(marker: InvalidationMarker) {
        self.marker = marker
        let recorded = try? marker.exists()
        gated = recorded != false
    }

    var pending: Bool {
        lock.withLock { gated }
    }

    func begin(passcodeMissing: Bool, activation: Bool = false) -> Action {
        AccountStorage.withWrite {
            if passcodeMissing {
                unrecordedAbsence = true
            }
            if draining != nil {
                if activation, !activationAttempt {
                    retryRequested = true
                }
                return .busy
            }

            let action: Action
            do {
                var recorded = try marker.exists()
                if !recorded, unrecordedAbsence {
                    // Only an observed absence can establish a new obligation.
                    // Retain it in memory until a write is confirmed.
                    try marker.record()
                    recorded = try marker.exists()
                    guard recorded else { throw CocoaError(.fileWriteUnknown) }
                }
                unrecordedAbsence = false
                action = recorded ? .clear : .ready
            } catch {
                // An unreadable marker closes access but never authorizes deletion.
                action = .suspend
            }
            lock.withLock { gated = action != .ready }
            if action != .ready {
                draining = action
                activationAttempt = activation
            }
            return action
        }
    }

    func finish(clearStores: () throws -> Void) -> Completion {
        defer {
            draining = nil
            retryRequested = false
        }
        if draining == .clear {
            do {
                guard try marker.exists() else { throw CocoaError(.fileReadUnknown) }
                try clearStores()
                try AccountStorage.withWrite {
                    try marker.remove()
                    guard try !marker.exists() else { throw CocoaError(.fileWriteUnknown) }
                    unrecordedAbsence = false
                    lock.withLock { gated = false }
                }
                return .recovered
            } catch {
                // Both stores and the marker must clear before admitting writes.
            }
        }
        return retryRequested ? .retry : .blocked
    }
}
