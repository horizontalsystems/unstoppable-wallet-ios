import MarketKit
import RxRelay
import RxSwift

public class CoinManager {
    private let marketKit: Kit
    private let walletManager: WalletManager

    public init(marketKit: Kit, walletManager: WalletManager) {
        self.marketKit = marketKit
        self.walletManager = walletManager
    }

    private func customToken(query: TokenQuery) -> Token? {
        walletManager.activeWallets.first(where: { $0.token.blockchainType == query.blockchainType && $0.token.type == query.tokenType })?.token
    }
}

/// The token-lookup seam converters depend on. Mirrors Android's ICoinManager and lets
/// a converter be tested without standing up MarketKit and the wallet manager.
public protocol ICoinManager {
    func token(query: TokenQuery) throws -> Token?
}

extension CoinManager: ICoinManager {
    public func token(query: TokenQuery) throws -> Token? {
        try marketKit.token(query: query) ?? customToken(query: query)
    }
}
