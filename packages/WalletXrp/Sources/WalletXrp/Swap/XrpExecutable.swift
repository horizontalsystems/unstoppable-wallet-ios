import Foundation
import MarketKit
import WalletCore

public struct XrpExecutable: ISwapExecutable {
    public let token: Token
    public let address: String
    public let amount: Decimal
    /// The provider's crediting identifier: a field of the Payment, never a memo.
    public let destinationTag: UInt32?
}
