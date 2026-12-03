import Foundation
import MarketKit
import TonSwift
import WalletCore

struct TonSendPayload: ChainSendPayload {
    let token: Token
    let amount: Decimal
    let address: FriendlyAddress
    let memo: String?
}

extension SendData {
    static func ton(token: Token, amount: Decimal, address: FriendlyAddress, memo: String?) -> SendData {
        .chain(TonSendPayload(token: token, amount: amount, address: address, memo: memo))
    }

    var tonPayload: TonSendPayload? {
        if case let .chain(payload) = self {
            return payload as? TonSendPayload
        }
        return nil
    }
}
