import MarketKit

struct ZanoExecutable: ISwapExecutable {
    let token: Token
    let address: String
    let amount: ZanoSendAmount
    let memo: String?
}
