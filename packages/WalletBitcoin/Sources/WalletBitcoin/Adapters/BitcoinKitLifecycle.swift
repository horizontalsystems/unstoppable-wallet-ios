import BitcoinCore
import Foundation

/// Runs every call that can start or stop the sync of a kit on one serial queue. The kit claims the restart after a new key
/// and starts it in two steps: a `start()` in between would start a second scan beside it.
///
/// `@unchecked Sendable`: `isStopped` is used on `queue` only, and this class calls `kit`, which is not `Sendable`, only
/// there. The adapter also uses the same kit from other threads, which relies on the kit's own synchronisation.
final class BitcoinKitLifecycle: @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.horizontalsystems.wallet-bitcoin.kit-lifecycle", qos: .userInitiated)
    private let kit: AbstractKit
    private var isStopped = false

    init(kit: AbstractKit) {
        self.kit = kit
    }

    /// Also restarts a sync that has failed. `start()` and `stop()` return when the kit has started or stopped: a new kit may
    /// open the same database right after `stop()`. The kit calls its delegate on a queue of its own, so waiting is safe.
    func start() {
        queue.sync {
            isStopped = false
            kit.start()
        }
    }

    func stop() {
        queue.sync {
            isStopped = true
            kit.stop()
        }
    }

    /// Does not wait: it is called from a task. Does nothing after `stop()`: a sync failure that reaches the kit during its
    /// `stop()` can leave it waiting for a key, and it would then start again.
    func publicKeysUpdated() {
        queue.async { [weak self] in
            guard let self, !isStopped else {
                return
            }

            kit.publicKeysUpdated()
        }
    }
}
