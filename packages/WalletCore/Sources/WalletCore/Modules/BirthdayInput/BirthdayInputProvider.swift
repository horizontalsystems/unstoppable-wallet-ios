import Foundation
import MarketKit
import MoneroKit
import ZODLSwiftWalletSDK

/// The heights and dates of a blockchain whose wallets scan from a birthday height.
public protocol IBirthdayInputProvider {
    var lastBlockHeight: Int { get }
    func height(date: Date) -> Int
    func date(height: Int) -> Date
}

enum BirthdayInputProviderFactory {
    static func provider(blockchainType: BlockchainType) -> IBirthdayInputProvider? {
        if let provider = Core.instance?.registry.restoreSettingsCapability(for: blockchainType)?.birthdayInputProvider(blockchainType: blockchainType) {
            return provider
        }

        switch blockchainType {
        case .zcash: return ZCashBirthdayInputProvider()
        case .monero: return MoneroBirthdayInputProvider()
        case .zano: return ZanoBirthdayInputProvider()
        default: return nil
        }
    }
}

class ZCashBirthdayInputProvider: IBirthdayInputProvider {
    var lastBlockHeight: Int {
        ZcashAdapter.newBirthdayHeight(network: ZcashNetworkBuilder.network(for: ZcashAdapter.networkType))
    }

    func height(date: Date) -> Int {
        ZcashAdapter.estimateBirthdayHeight(date: date)
    }

    func date(height: Int) -> Date {
        Date(timeIntervalSince1970: .init(ZcashAdapter.estimateBirthdayTime(for: height)))
    }
}

class MoneroBirthdayInputProvider: IBirthdayInputProvider {
    var lastBlockHeight: Int {
        height(date: Date())
    }

    func height(date: Date) -> Int {
        Int(MoneroKit.RestoreHeight.getHeight(date: date))
    }

    func date(height: Int) -> Date {
        MoneroKit.RestoreHeight.getDate(height: Int64(height))
    }
}
