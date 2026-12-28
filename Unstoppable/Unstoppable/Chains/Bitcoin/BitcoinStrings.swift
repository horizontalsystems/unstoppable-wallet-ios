import Foundation
import MarketKit
import WalletBitcoin
import WalletCore

enum BitcoinStrings {
    /// The app's bundle name, as the other screens name the app.
    static var appName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? ""
    }
}

extension BtcRestoreMode {
    func title(blockchain: Blockchain) -> String {
        switch self {
        case .blockchair: return "Blockchair API"
        case .hybrid: return "sync_mode.hybrid".localized
        case .blockchain: return "sync_mode.from_blockchain".localized(blockchain.name)
        }
    }

    var description: String {
        switch self {
        case .blockchair: return "btc_restore_mode.blockchair".localized
        case .hybrid: return "btc_restore_mode.hybrid".localized
        case .blockchain: return "btc_restore_mode.blockchain".localized
        }
    }
}

extension TransactionDataSortMode {
    var title: String {
        "btc_transaction_sort_mode.\(self)".localized
    }

    var description: String {
        "btc_transaction_sort_mode.\(self).description".localized
    }
}
