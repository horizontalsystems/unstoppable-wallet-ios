import Combine
import Foundation

/// The current time and the one-shot timer behind request deadlines
protocol IWCExpirationClock: AnyObject {
    var now: Date { get }
    /// one-shot; cancelling the returned token before it fires prevents the call
    func schedule(after delay: TimeInterval, _ fire: @escaping () -> Void) -> AnyCancellable
}

final class WCExpirationClock: IWCExpirationClock {
    var now: Date {
        Date()
    }

    func schedule(after delay: TimeInterval, _ fire: @escaping () -> Void) -> AnyCancellable {
        Timer.publish(every: delay, on: .main, in: .common)
            .autoconnect()
            .first()
            .sink { _ in fire() }
    }
}
