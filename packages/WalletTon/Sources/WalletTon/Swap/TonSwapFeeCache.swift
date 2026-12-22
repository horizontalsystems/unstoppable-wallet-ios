import Foundation
import MarketKit

/// The fee of the last previewed TON transfer, reused when the same transfer is rebuilt at commit.
/// The wallet's own fee does not depend on the recipient, so the real deposit needs no second emulation:
/// tonapi.io rate-limits keyless clients, and a second burst right after the preview's was refused (429).
final class TonSwapFeeCache {
    /// What the fee does depend on: the sending wallet (an undeployed one pays for its deployment) and the
    /// comment, which enlarges the message. A commit that differs in either is estimated on its own.
    struct Key: Equatable {
        let token: Token
        let amountIn: Decimal
        let sender: String
        let comment: String?
    }

    private let lock = NSLock()
    private var entry: (key: Key, fee: Decimal)?

    func fee(key: Key) -> Decimal? {
        lock.lock()
        defer { lock.unlock() }

        guard let entry, entry.key == key else {
            return nil
        }

        return entry.fee
    }

    func set(fee: Decimal, key: Key) {
        lock.lock()
        defer { lock.unlock() }

        entry = (key, fee)
    }
}
