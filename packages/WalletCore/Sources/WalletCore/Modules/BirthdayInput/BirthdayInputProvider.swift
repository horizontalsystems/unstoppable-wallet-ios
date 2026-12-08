import Foundation
import MarketKit

/// The heights and dates of a blockchain whose wallets scan from a birthday height.
public protocol IBirthdayInputProvider {
    var lastBlockHeight: Int { get }
    func height(date: Date) -> Int
    func date(height: Int) -> Date
}

enum BirthdayInputProviderFactory {
    static func provider(blockchainType: BlockchainType) -> IBirthdayInputProvider? {
        Core.instance?.registry.restoreSettingsCapability(for: blockchainType)?.birthdayInputProvider(blockchainType: blockchainType)
    }
}
