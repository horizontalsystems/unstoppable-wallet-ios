import Combine
import Foundation
@testable import WalletCore

/// Time moves only through `advance`. Starts at the real time rounded up to a whole second, as deadlines are whole seconds.
final class WCManualExpirationClock: IWCExpirationClock {
    private struct Entry {
        let id: Int
        let date: Date
        let fire: () -> Void
    }

    private let lock = NSLock()
    private var current: Date
    private var entries = [Entry]()
    private var lastId = 0

    init(now: Date = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.up))) {
        current = now
    }

    var now: Date {
        lock.withLock { current }
    }

    /// timers armed and not yet fired or cancelled
    var scheduledCount: Int {
        lock.withLock { entries.count }
    }

    func schedule(after delay: TimeInterval, _ fire: @escaping () -> Void) -> AnyCancellable {
        let id = lock.withLock {
            lastId += 1
            entries.append(Entry(id: lastId, date: current.addingTimeInterval(delay), fire: fire))
            return lastId
        }
        return AnyCancellable { [weak self] in self?.remove(id: id) }
    }

    /// moves `now`, then fires every due timer once, earliest first, on the calling thread
    func advance(by interval: TimeInterval) {
        let due = lock.withLock {
            current = current.addingTimeInterval(interval)
            let due = entries.filter { $0.date <= current }.sorted { $0.date < $1.date }
            entries.removeAll { $0.date <= current }
            return due
        }
        due.forEach { $0.fire() }
    }

    private func remove(id: Int) {
        lock.withLock { entries.removeAll { $0.id == id } }
    }
}
