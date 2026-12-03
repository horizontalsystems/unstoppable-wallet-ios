import Foundation
import MarketKit
import TonSwift
import WalletCore

public struct TonExecutable: ISwapExecutable {
    enum Kind {
        /// Server-built TonConnect-style transaction: build the transfer from it and sign.
        case param(SendTransactionParam)
        /// Plain transfer to a deposit address, built locally through the send adapter.
        case transfer(TonTransferExecution)
    }

    public let token: Token
    let kind: Kind?
}

public struct TonTransferExecution {
    public let recipient: FriendlyAddress
    public let amount: Decimal
    public let comment: String?

    public init(recipient: FriendlyAddress, amount: Decimal, comment: String?) {
        self.recipient = recipient
        self.amount = amount
        self.comment = comment
    }
}
