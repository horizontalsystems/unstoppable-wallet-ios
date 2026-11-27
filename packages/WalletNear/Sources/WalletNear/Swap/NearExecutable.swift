import Foundation
import MarketKit
import WalletCore

struct NearExecutable: ISwapExecutable {
    let token: Token
    let address: String
    let amount: Decimal
    /// What the confirmation showed: a token send is refused without it, and the kit refuses one
    /// whose storage deposit changed since.
    let estimate: NearSendEstimate?
}
