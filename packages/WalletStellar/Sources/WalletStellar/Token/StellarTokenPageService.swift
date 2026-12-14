import Combine
import Foundation
import StellarKit
import WalletCore

/// The balance the Stellar network locks on the account: `amount` is the whole locked balance, `assets` the codes of
/// the account's classic assets, sorted, each holding a reserve.
public struct StellarLockInfo: Sendable {
    public let amount: Decimal
    public let assets: [String]
}

/// The state the Stellar token page shows: the locked balance of the account.
public final class StellarTokenPageService {
    private let stellarKit: StellarKit.Kit
    private let asset: StellarKit.Asset

    /// nil unless `adapter` is a Stellar adapter. Every Stellar wallet has the Stellar page.
    public init?(adapter: IAdapter) {
        guard let adapter = adapter as? StellarAdapter else {
            return nil
        }

        stellarKit = adapter.stellarKit
        asset = adapter.asset
    }

    /// The locked balance shows on the native page only; nil for a classic asset or before the account is known.
    public var lockInfo: StellarLockInfo? {
        guard let account = stellarKit.account, asset.isNative else {
            return nil
        }

        return StellarLockInfo(amount: account.lockedBalance, assets: Array(account.assetBalanceMap.keys).filter { !$0.isNative }.map(\.code).sorted())
    }

    /// Emits when the account changes; may emit on any queue.
    public var changedPublisher: AnyPublisher<Void, Never> {
        stellarKit.accountPublisher
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}
