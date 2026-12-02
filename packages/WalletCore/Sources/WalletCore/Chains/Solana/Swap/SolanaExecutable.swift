import Foundation
import MarketKit

public struct SolanaExecutable: ISwapExecutable {
    enum Kind {
        /// Server-built transaction message: sign it and submit.
        case raw(Data)
        /// Plain SOL / SPL transfer to a deposit address (no memo can ride it).
        case transfer(SolanaTransferExecution)
    }

    public let token: Token
    let kind: Kind?
}

public struct SolanaTransferExecution {
    public let toAddress: String
    public let amount: Decimal

    public init(toAddress: String, amount: Decimal) {
        self.toAddress = toAddress
        self.amount = amount
    }
}
