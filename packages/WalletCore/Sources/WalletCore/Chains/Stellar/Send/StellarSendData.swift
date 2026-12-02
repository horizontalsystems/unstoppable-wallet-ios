import Foundation
import StellarKit

public enum StellarSendData {
    case payment(asset: StellarKit.Asset, amount: Decimal, accountId: String)
    case changeTrust(asset: StellarKit.Asset, limit: Decimal)
}
