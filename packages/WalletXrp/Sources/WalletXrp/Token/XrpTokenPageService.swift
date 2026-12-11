import Combine
import Foundation
import WalletCore
import XrpKit

/// The reserve the XRP Ledger locks on a funded account (Android `XrpAdapter.reserveInfo`): the base reserve, one owner
/// reserve per trust line, and one per other owned object (offers, escrows, ...).
public struct XrpReserveSnapshot: Sendable {
    public let baseReserve: Decimal
    public let ownerReserve: Decimal
    /// The whole locked amount, the account's minimum balance.
    public let total: Decimal
    /// The currency codes of the account's trust lines, as shown (`XrpKit.Kit.displayCurrencyCode`).
    public let trustLineCodes: [String]
    /// Owned objects that are not trust lines, each costing one owner reserve.
    public let otherObjectCount: Int
}

/// The state the native XRP token page shows: whether the account is activated, and its reserve.
public final class XrpTokenPageService {
    private let adapter: XrpAdapter

    /// nil unless `adapter` is the native XRP adapter: an issued token has the generic page.
    public init?(adapter: IAdapter) {
        guard let adapter = adapter as? XrpAdapter else {
            return nil
        }

        self.adapter = adapter
    }

    public var accountActive: Bool {
        adapter.accountActivated
    }

    /// The reserve is a property of a funded account: nil before the first deposit, when nothing is locked.
    public var reserve: XrpReserveSnapshot? {
        guard adapter.accountActivated else {
            return nil
        }

        let reserveInfo = adapter.reserveInfo

        return XrpReserveSnapshot(
            baseReserve: reserveInfo.baseReserve,
            ownerReserve: reserveInfo.ownerReserve,
            total: reserveInfo.total,
            trustLineCodes: reserveInfo.trustLines.map { XrpKit.Kit.displayCurrencyCode($0.currency) },
            otherObjectCount: reserveInfo.otherObjectCount
        )
    }

    /// Emits when the account state, the ledger state or the trust lines change; may emit on any queue.
    public var changedPublisher: AnyPublisher<Void, Never> {
        Publishers.Merge3(
            adapter.xrpKit.accountStatePublisher.map { _ in () },
            adapter.xrpKit.ledgerStatePublisher.map { _ in () },
            adapter.xrpKit.trustLinesPublisher.map { _ in () }
        )
        .eraseToAnyPublisher()
    }
}
