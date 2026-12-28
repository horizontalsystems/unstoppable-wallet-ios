import MarketKit
import WalletCore

struct BitcoinResendRequest {
    let token: Token
    let transaction: BitcoinOutgoingTransactionRecord
    let type: ResendTransactionType
}
