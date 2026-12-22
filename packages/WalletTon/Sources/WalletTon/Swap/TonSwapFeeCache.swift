import Foundation
import MarketKit

/// The fee of the last previewed TON transfer, reused when the same transfer is rebuilt at commit.
/// The wallet's own fee does not depend on the recipient, so the real deposit needs no second emulation:
/// tonapi.io rate-limits keyless clients, and a second burst right after the preview's was refused (429).
final class TonSwapFeeCache {
    struct Key: Equatable {
        let token: Token
        let amountIn: Decimal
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
