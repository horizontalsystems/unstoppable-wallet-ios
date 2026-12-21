import Foundation
import GRDB

/// Retries the creation of an adapter whose kit failed to open: after 2, 5 and 15 seconds, one retry pending at a
/// time. The count starts again after a success or for another account.
/// WalletMonero and WalletZano each keep an identical copy of this file on purpose: keep them in step.
final class AdapterInitRetry {
    private static let delays: [TimeInterval] = [2, 5, 15]

    private let lock = NSLock()
    private var accountId: String?
    private var attempt = 0
    private var pending = false
    private var failed = false
    /// The last retry was used and failed again: nothing is scheduled until a refresh or a success.
    private var exhausted = false

    /// An explicit refresh: the retries count again from the first delay, and reports whether the adapter must be
    /// created again now.
    func restartForRefresh() -> Bool {
        lock.withLock {
            attempt = 0
            exhausted = false
            return failed
        }
    }

    /// Every retry was used for `accountId` and the last one failed: the adapter is created again only by a refresh.
    func hasGivenUp(accountId: String) -> Bool {
        lock.withLock {
            exhausted && self.accountId == accountId
        }
    }

    func didSucceed(accountId: String) {
        lock.withLock {
            self.accountId = accountId
            attempt = 0
            failed = false
            exhausted = false
        }
    }

    /// Schedules `retry` unless one is pending or every delay was used for this account.
    func didFail(accountId: String, retry: @escaping () -> Void) {
        let delay: TimeInterval? = lock.withLock {
            if self.accountId != accountId {
                self.accountId = accountId
                attempt = 0
                exhausted = false
            }

            failed = true

            guard !pending else {
                return nil
            }

            guard attempt < Self.delays.count else {
                exhausted = true
                return nil
            }

            let delay = Self.delays[attempt]
            attempt += 1
            pending = true
            return delay
        }

        guard let delay else {
            return
        }

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else {
                return
            }

            retryFired()
            retry()
        }
    }

    private func retryFired() {
        lock.withLock { pending = false }
    }
}

/// A description of a kit error that is safe to log: type and case names, a database result code, or a Foundation
/// domain and code. Never associated values, messages, paths or the seed.
enum SanitizedErrorDescription {
    static func description(of error: Error) -> String {
        let typeName = String(reflecting: type(of: error))

        if let databaseError = error as? DatabaseError {
            return "\(typeName)(\(databaseError.extendedResultCode.rawValue))"
        }

        let mirror = Mirror(reflecting: error)
        if mirror.displayStyle == .enum {
            if let caseName = mirror.children.first?.label {
                return "\(typeName).\(caseName)"
            }

            // A case without associated values prints as its name. Only for the kits' errors: they have no custom
            // description.
            if typeName.hasPrefix("MoneroKit.") || typeName.hasPrefix("ZanoKit.") {
                return "\(typeName).\(String(describing: error))"
            }
        }

        if type(of: error) is NSError.Type {
            let nsError = error as NSError
            return "\(typeName)(\(nsError.domain) \(nsError.code))"
        }

        return typeName
    }
}
