import Foundation

/// Hashes of sent transactions that could not be saved, per hash storage, for the whole process. A kit is recreated on an
/// account switch or an RPC source change, and the manager of the new kit must still see and save the hashes of the old one.
///
/// Deliberate trade-off: the hashes live in memory only. A second durable store would fail under the same disk conditions as
/// the hash storage, so after an app restart a protected transaction whose hash was never saved can show as unprotected.
///
/// Entries of a deleted wallet stay in memory until the process exits. That is harmless: the key is unique per account.
///
/// Accepted race: during a kit switch the old and the new kit may both run a pass for one key, so a save from memory can
/// write back a row the other pass has just removed. The next pass looks that hash up and removes it again, so the state
/// heals itself, and no lock is held across storage I/O.
// @unchecked: all mutable state is guarded by `lock`.
final class MerkleUnsavedHashes: @unchecked Sendable {
    static let shared = MerkleUnsavedHashes()

    private let lock = NSLock()
    private var hashesByKey = [String: Set<Data>]()

    func hashes(key: String) -> Set<Data> {
        lock.withLock { hashesByKey[key] ?? [] }
    }

    func contains(hash: Data, key: String) -> Bool {
        lock.withLock { hashesByKey[key]?.contains(hash) ?? false }
    }

    func insert(hash: Data, key: String) {
        lock.withLock { _ = hashesByKey[key, default: []].insert(hash) }
    }

    func remove(hashes: some Sequence<Data>, key: String) {
        lock.withLock {
            guard var stored = hashesByKey[key] else {
                return
            }

            stored.subtract(hashes)
            hashesByKey[key] = stored.isEmpty ? nil : stored
        }
    }
}
