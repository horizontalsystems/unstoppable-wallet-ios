import MarketKit
import WalletCore
import ZODLSwiftWalletSDK

struct ZcashExecutable: ISwapExecutable {
    let token: Token
    let proposal: Proposal?
}
