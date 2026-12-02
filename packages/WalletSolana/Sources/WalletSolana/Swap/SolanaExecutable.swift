import Foundation
import MarketKit
import WalletCore

struct SolanaExecutable: ISwapExecutable {
    enum Kind {
        /// Server-built transaction message: sign it and submit.
        case raw(Data)
        /// Plain SOL / SPL transfer to a deposit address (no memo can ride it).
        case transfer(SolanaTransferExecution)
    }

    let token: Token
    let kind: Kind?
}

struct SolanaTransferExecution {
    let toAddress: String
    let amount: Decimal
}
