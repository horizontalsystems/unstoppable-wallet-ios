import Foundation
import MarketKit
import WalletCore

struct XrpExecutable: ISwapExecutable {
    let token: Token
    let address: String
    let amount: Decimal
    /// The provider's crediting identifier: a field of the Payment, never a memo.
    let destinationTag: UInt32?
}
