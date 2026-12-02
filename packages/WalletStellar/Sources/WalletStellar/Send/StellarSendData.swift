import Foundation
import StellarKit
import WalletCore

enum StellarSendData {
    case payment(asset: StellarKit.Asset, amount: Decimal, accountId: String)
    case changeTrust(asset: StellarKit.Asset, limit: Decimal)
}
