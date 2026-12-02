import Foundation
import MarketKit
import WalletCore

struct SolanaSendPayload: ChainSendPayload {
    let token: Token
    let amount: Decimal
    let address: String
    let memo: String?
}

extension SendData {
    static func solana(token: Token, amount: Decimal, address: String, memo: String?) -> SendData {
        .chain(SolanaSendPayload(token: token, amount: amount, address: address, memo: memo))
    }

    var solanaPayload: SolanaSendPayload? {
        if case let .chain(payload) = self {
            return payload as? SolanaSendPayload
        }
        return nil
    }
}
