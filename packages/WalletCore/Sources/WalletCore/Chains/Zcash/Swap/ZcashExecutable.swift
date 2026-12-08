import MarketKit
import ZODLSwiftWalletSDK

public struct ZcashExecutable: ISwapExecutable {
    public let token: Token
    public let proposal: Proposal?
}
