import Combine
import Foundation

/// A background read that waits for the user. `serve` runs with the secret of the next read the user starts.
struct PendingSecretRequest {
    let purpose: SecretPurpose
    let serve: @Sendable (borrowing AccountSecret) throws -> Void
}

/// The parked background reads of each account, in memory only. Nothing is parked while the keychain is the only source.
/// `@unchecked Sendable`: the mutable state is read and written under `lock` only.
final class PendingSecretRequestStore: @unchecked Sendable {
    private let lock = NSLock()
    private var requests = [String: [ParkedRequest]]()
    /// The generation of the last request parked for each account and purpose, whether that request still waits, is being
    /// served or was served. Kept for what waits or, while a drain of the account is active, for all that was parked.
    private var latestGenerations = [String: [SecretPurpose: Int]]()
    private var lastGeneration = 0
    /// The account ids of the drains being served, by drain id. The removal of an account takes its drains out.
    private var activeDrains = [Int: String]()
    private var lastDrainId = 0

    private let accountUpdatedSubject = PassthroughSubject<String, Never>()

    /// Sends the id of an account whose pending requests changed. Delivers on an arbitrary thread.
    var accountUpdatedPublisher: AnyPublisher<String, Never> {
        accountUpdatedSubject.eraseToAnyPublisher()
    }

    /// A request with the same purpose replaces the one already parked, so a retried read waits once.
    func park(_ request: PendingSecretRequest, for accountId: String) {
        lock.withLock {
            lastGeneration += 1
            latestGenerations[accountId, default: [:]][request.purpose] = lastGeneration
            enqueue(ParkedRequest(generation: lastGeneration, request: request), for: accountId)
        }
        notifyUpdated(accountId: accountId)
    }

    func pending(for accountId: String) -> [PendingSecretRequest] {
        lock.withLock { requests[accountId]?.map(\.request) ?? [] }
    }

    func remove(accountId: String) {
        let removed = lock.withLock {
            activeDrains = activeDrains.filter { $0.value != accountId }
            latestGenerations[accountId] = nil
            return requests.removeValue(forKey: accountId)
        }
        if removed != nil {
            notifyUpdated(accountId: accountId)
        }
    }

    func clear() {
        let accountIds = lock.withLock {
            let accountIds = Array(requests.keys)
            requests = [:]
            activeDrains = [:]
            latestGenerations = [:]
            return accountIds
        }
        accountIds.forEach { notifyUpdated(accountId: $0) }
    }

    /// Called under `lock`. Replaces the waiting request of the same purpose.
    private func enqueue(_ parked: ParkedRequest, for accountId: String) {
        requests[accountId, default: []].removeAll { $0.request.purpose == parked.request.purpose }
        requests[accountId, default: []].append(parked)
    }
}

/// For `SecretReader`, which calls all but `notifyUpdated` while it holds a secret and notifies when it no longer does.
extension PendingSecretRequestStore {
    /// A request with its place in the order of all `park` calls.
    struct ParkedRequest {
        let generation: Int
        let request: PendingSecretRequest
    }

    struct Drain {
        let id: Int
        let accountId: String
        let requests: [ParkedRequest]
    }

    /// Takes the requests out, so that two concurrent reads do not serve one twice. Every drain ends with `finish`. Does not
    /// notify.
    func drain(for accountId: String) -> Drain {
        lock.withLock {
            lastDrainId += 1
            activeDrains[lastDrainId] = accountId
            return Drain(id: lastDrainId, accountId: accountId, requests: requests.removeValue(forKey: accountId) ?? [])
        }
    }

    /// False once the account of the drain was removed: its remaining requests must not be served.
    func isActive(_ drain: Drain) -> Bool {
        lock.withLock { activeDrains[drain.id] != nil }
    }

    /// Puts back each of the `failed` requests of the drain that is still the last one parked for its purpose. One that was
    /// followed by a newer one is obsolete, whether the newer one waits, is being served by another drain or was served
    /// already. So of two overlapping drains that both fail the newer request is left, whichever ends first. Puts nothing
    /// back when the account was removed since the drain. Does not notify.
    func finish(_ drain: Drain, restoring failed: [ParkedRequest]) {
        lock.withLock {
            guard activeDrains.removeValue(forKey: drain.id) != nil else {
                return
            }

            for parked in failed where latestGenerations[drain.accountId]?[parked.request.purpose] == parked.generation {
                enqueue(parked, for: drain.accountId)
            }

            // without an active drain only the waiting requests can be restored later
            if !activeDrains.values.contains(drain.accountId) {
                latestGenerations[drain.accountId] = requests[drain.accountId].map { waiting in
                    Dictionary(uniqueKeysWithValues: waiting.map { ($0.request.purpose, $0.generation) })
                }
            }
        }
    }

    func notifyUpdated(accountId: String) {
        accountUpdatedSubject.send(accountId)
    }
}
