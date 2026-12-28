import Combine
import Foundation
import RxSwift
import WalletCore

/// The parts of a wallet's balance, in coins.
public struct BitcoinBalanceSnapshot: Equatable, Sendable {
    public let available: Decimal
    /// Held by a time lock.
    public let locked: Decimal
    /// In transactions the network has not relayed yet.
    public let notRelayed: Decimal

    init(_ data: BitcoinBaseAdapter.BitcoinBalanceData) {
        available = data.available
        locked = data.locked
        notRelayed = data.notRelayed
    }
}

/// The state the token page of a Bitcoin-family wallet shows. Creating it has no side effect.
public final class BitcoinTokenPageService {
    private let adapter: BitcoinBaseAdapter

    init(adapter: BitcoinBaseAdapter) {
        self.adapter = adapter
    }

    public var balance: BitcoinBalanceSnapshot {
        BitcoinBalanceSnapshot(adapter.bitcoinBalanceData)
    }

    /// Emits each new balance, on a queue of the kit's; no replay. Each subscriber observes the adapter from its
    /// subscription until it cancels.
    public var balancePublisher: AnyPublisher<BitcoinBalanceSnapshot, Never> {
        Deferred { [adapter] in
            let subject = PassthroughSubject<BitcoinBalanceSnapshot, Never>()
            let disposable = adapter.bitcoinBalanceDataObservable
                .subscribe(onNext: { subject.send(BitcoinBalanceSnapshot($0)) })

            return subject.handleEvents(receiveCancel: { disposable.dispose() })
        }
        .eraseToAnyPublisher()
    }
}
