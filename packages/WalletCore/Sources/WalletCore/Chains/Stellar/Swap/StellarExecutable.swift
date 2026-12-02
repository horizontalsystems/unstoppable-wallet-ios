import MarketKit

public struct StellarExecutable: ISwapExecutable {
    public let token: Token
    let transactionData: StellarSendHelper.TransactionData
}
