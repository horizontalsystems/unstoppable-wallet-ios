import Foundation
import WalletCore

enum BitcoinResendError: LocalizedError {
    case unableToReplace

    var errorDescription: String? {
        "alert.unable_to_replace".localized
    }
}
