import Foundation
import MoneroKit
import WalletCore

/// Thrown by the swap broadcaster. A plain `Error`, as the swap send handler's own error was: `Error.smartDescription`
/// renders the case name.
enum MoneroSwapError: Error {
    /// The token has no Monero adapter.
    case noMoneroAdapter
    /// The deposit the wallet built does not pay the amount the order was created for. It was not sent.
    case depositMismatch
}

/// Thrown by the swap quote builder when the token has no Monero adapter. A `UserFacingError` with no description, as
/// the USwap provider's own error was: the send screen shows its generic copy, and `Error.smartDescription` renders
/// Foundation's generic description of the error.
enum MoneroSwapQuoteError: UserFacingError {
    case noMoneroAdapter

    var errorDescription: String? {
        nil
    }
}

/// Errors of the Monero kit and adapter, worded in this package's strings rather than the kit's English texts.
enum MoneroWalletError: PluginDescribedError {
    /// The amount is 0, or too large to be sent.
    case invalidAmount
    /// The wallet files must be restored from the recovery phrase.
    case seedRequired
    /// The wallet library reported an error.
    case nativeException
    /// The recovery phrase of the wallet is not valid.
    case invalidSeed

    var pluginErrorDescription: PluginErrorDescription {
        switch self {
        case .invalidAmount: return .custom(String(localized: "monero.error.invalid_amount", bundle: .module))
        case .seedRequired: return .custom(String(localized: "monero.error.seed_required", bundle: .module))
        case .nativeException: return .custom(String(localized: "monero.error.native_exception", bundle: .module))
        case .invalidSeed: return .custom(String(localized: "monero.error.invalid_seed", bundle: .module))
        }
    }
}

/// The kit could not confirm the broadcast: the transaction may have been sent.
struct MoneroTransactionMaybeSentError: PluginDescribedError, MaybeSentError, UserFacingError {
    var pluginErrorDescription: PluginErrorDescription {
        .custom(String(localized: "monero.error.transaction_commit_failed", bundle: .module))
    }
}

/// Why a slide sent nothing. A plain `Error` without a text of its own: the send screen presents it with its generic
/// copy, and `Error.smartDescription` renders the case name.
enum MoneroPreparedSendError: Error, Equatable {
    /// The prepared transaction was no longer valid (too old, the funds or the chain changed, the wallet was reopened)
    /// and was never broadcast. A new one is built, and the confirmation shows its amount and fee.
    case outdated
    /// The node could not be reached, and nothing was broadcast. The prepared transaction is kept, and the same slide
    /// sends it.
    case nodeUnreachable
    /// Another slide of the same confirmation is being sent. Says nothing about that one.
    case sendInProgress
}

extension PreparedSendError: @retroactive ConvertibleError {
    public var convertedError: Error {
        switch self {
        case .superseded, .discarded, .walletClosed, .expired, .fundsChanged, .chainReorganized: return MoneroPreparedSendError.outdated
        case .nodeUnreachable: return MoneroPreparedSendError.nodeUnreachable
        // A payment may exist: the node that refused it may have passed it on before, an earlier try of it may have
        // spent the inputs, or the kit does not know what became of it.
        case .inputsAlreadySpent, .rejectedByNode, .outcomeUnknown: return MoneroTransactionMaybeSentError()
        }
    }
}

extension MoneroCoreError: @retroactive ConvertibleError {
    public var convertedError: Error {
        switch self {
        case .transactionCommitFailed: return MoneroTransactionMaybeSentError()
        case .seedRequired: return MoneroWalletError.seedRequired
        case .nativeException: return MoneroWalletError.nativeException
        default: return self
        }
    }
}

extension MoneroKitError: @retroactive ConvertibleError {
    public var convertedError: Error {
        switch self {
        case .invalidSeed: return MoneroWalletError.invalidSeed
        default: return self
        }
    }
}

extension WalletStateError {
    /// The kit's fixed text of a native exception in 0.2.14 (`NativeCall.swift`); its other fixed texts are read from
    /// the kit's own errors.
    private static let nativeExceptionText = "The wallet library reported an error"

    /// What the wallet row shows for a wallet that is not synced. A start error carries the kit's fixed or sanitised
    /// text: the texts of the kit's own errors are shown in this package's words, any other text as it is.
    var moneroMessage: String {
        switch self {
        case let .startError(text?):
            switch text {
            case MoneroCoreError.seedRequired.localizedDescription: return MoneroWalletError.seedRequired.localizedDescription
            case Self.nativeExceptionText: return MoneroWalletError.nativeException.localizedDescription
            case MoneroKitError.invalidSeed.localizedDescription: return MoneroWalletError.invalidSeed.localizedDescription
            default: return text
            }
        default:
            return convertedError.localizedDescription
        }
    }
}

/// Thrown by the adapter in place of the kit's `walletNotInitialized`, which the kit raises whenever it holds no open
/// wallet: while it waits for a previous kit to close, while it reopens the wallet, after an open failed, and after it
/// was stopped. The texts are the ones the send form shows for these states.
enum MoneroWalletNotOpenError: PluginDescribedError, UserFacingError, Equatable {
    /// The wallet is being opened, or was just started again; it is expected to be there shortly.
    case syncing
    /// The wallet failed to open and was not started again, or there is no connection.
    case notSynced
    /// This adapter was stopped: another one replaces it after a node switch.
    case replaced

    /// Whether the same call can succeed within seconds. For `replaced` that holds only for a caller that looks the
    /// adapter up again.
    var isTransient: Bool {
        switch self {
        case .syncing, .replaced: return true
        case .notSynced: return false
        }
    }

    var pluginErrorDescription: PluginErrorDescription {
        switch self {
        case .syncing: return .tokenSyncing
        case .notSynced, .replaced: return .tokenNotSynced
        }
    }
}

/// What the adapter does and reports when the kit has no open wallet. A kit that reports "not started" has its start
/// queued and opens the wallet by itself. The kit does not recover by itself in three cases, and each needs a
/// different call:
/// - an open that failed leaves it `notSynced`: `restart()`;
/// - a restart can leave it stopped while it still reports its last state, `synced` included: `KitManager` never
///   forgets a kit that once waited for another, and `Kit._restart()` does not start again while one is remembered.
///   `start()` starts such a kit, and does nothing to a started one;
/// - a start whose second try failed leaves it `connecting` for good: `restart()`, once that has lasted too long to
///   be an open in progress.
/// With no connection (`idle`) the kit ignores both calls, so nothing is done.
enum MoneroWalletRecovery {
    enum Action: Equatable {
        case none
        case start
        case restart
    }

    /// The shortest time between two recovery calls, so that the screens' retries and refreshes do not pile up
    /// restarts on the kit's queue.
    static let interval: TimeInterval = 10
    /// How long after a recovery call a kit that still reports a failed open is taken to be about to start: the call
    /// is only queued, and the state changes when the kit gets to it.
    static let settleInterval: TimeInterval = 1
    /// How long a started kit may stay without a wallet before it is restarted.
    static let stuckInterval: TimeInterval = 30

    /// - Parameters:
    ///   - sinceRecovery: time since the last recovery call, nil if there was none.
    ///   - notOpenFor: how long calls have been finding no wallet.
    static func resolve(stopped: Bool, state: WalletState, sinceRecovery: TimeInterval?, notOpenFor: TimeInterval) -> (error: MoneroWalletNotOpenError, action: Action) {
        if stopped {
            return (.replaced, .none)
        }

        let canRecover = sinceRecovery.map { $0 >= interval } ?? true

        switch state {
        case .idle:
            return (.notSynced, .none)
        case .notSynced(error: .notStarted):
            // the start is queued, or was never asked for: `start()` does nothing in the first case, where a restart
            // would open the wallet twice
            return (.syncing, canRecover ? .start : .none)
        case .notSynced:
            if canRecover {
                return (.syncing, .restart)
            }
            if let sinceRecovery, sinceRecovery < settleInterval {
                return (.syncing, .none)
            }
            return (.notSynced, .none)
        case .connecting(waiting: true):
            // waiting for the previous kit to close, which can take long; a restart would only queue behind it
            return (.syncing, .none)
        case .connecting, .syncing, .synced:
            guard canRecover else {
                return (.syncing, .none)
            }
            return (.syncing, notOpenFor >= stuckInterval ? .restart : .start)
        }
    }
}

/// Repeats a call that fails because the wallet is not open, for a short time: a kit that is waiting for the previous
/// one to close, or reopening the wallet after a long background, has it open within seconds, and the screen that asked
/// then gets its answer instead of an error. Any other error, a failure that is not transient, and a wallet still
/// closed at the deadline, is thrown.
enum MoneroWalletOpenWait {
    static let timeout: TimeInterval = 5
    static let interval: TimeInterval = 0.5

    static func run<T>(timeout: TimeInterval = timeout, interval: TimeInterval = interval, attempt: () throws -> T) async throws -> T {
        let deadline = Date().addingTimeInterval(timeout)

        while true {
            do {
                return try attempt()
            } catch let error as MoneroWalletNotOpenError {
                guard error.isTransient, Date().addingTimeInterval(interval) <= deadline else {
                    throw error
                }

                try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }
}

/// Repeats a fee estimate that fails for a reason that passes: the kit reports the wallet's leftover error of an
/// earlier call, such as a refresh that failed a moment ago, as the failure of the estimate
/// (`transactionEstimationFailed`). That error is thrown when it is still there at the deadline. Every other error is
/// thrown at once: an amount or an address that is not valid stays so, short funds are the answer, and a wallet that
/// is not open was waited for by `MoneroWalletOpenWait` already.
enum MoneroEstimateRetry {
    static let timeout: TimeInterval = 10
    static let interval: TimeInterval = 0.5

    static func isRetryable(_ error: Error) -> Bool {
        if case MoneroKit.MoneroCoreError.transactionEstimationFailed = error {
            return true
        }
        return false
    }

    /// Seconds on a clock that only runs forward: a change of the device's date neither ends the retries early nor
    /// keeps them going.
    static func uptime() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    static func pause(_ seconds: TimeInterval) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// `now` and `sleep` are the clock and the wait between two tries; tests pass their own.
    static func run<T>(
        timeout: TimeInterval = timeout, interval: TimeInterval = interval,
        now: () -> TimeInterval = uptime, sleep: (TimeInterval) async throws -> Void = pause,
        attempt: () async throws -> T
    ) async throws -> T {
        let deadline = now() + timeout

        while true {
            do {
                return try await attempt()
            } catch {
                guard isRetryable(error), now() + interval <= deadline else {
                    throw error
                }

                try await sleep(interval)
            }
        }
    }
}
