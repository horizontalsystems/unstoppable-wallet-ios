import BitcoinCore
import MarketKit
import WalletCore

struct UtxoExecutable: ISwapExecutable {
    let token: Token
    let sendParameters: SendParameters?
}
