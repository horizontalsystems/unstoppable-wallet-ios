import Foundation
import MarketKit
import TonSwift
import WalletCore

struct TonExecutable: ISwapExecutable {
    enum Kind {
        /// Server-built TonConnect-style transaction: build the transfer from it and sign.
        case param(SendTransactionParam)
        /// Plain transfer to a deposit address, built locally through the send adapter.
        case transfer(TonTransferExecution)
    }

    let token: Token
    let kind: Kind?
}

struct TonTransferExecution {
    let recipient: FriendlyAddress
    let amount: Decimal
    let comment: String?
}
