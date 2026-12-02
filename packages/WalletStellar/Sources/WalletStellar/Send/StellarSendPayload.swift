import MarketKit
import WalletCore

struct StellarSendPayload: ChainSendPayload {
    let data: StellarSendData
    let token: Token
    let memo: String?
}

extension SendData {
    static func stellar(data: StellarSendData, token: Token, memo: String?) -> SendData {
        .chain(StellarSendPayload(data: data, token: token, memo: memo))
    }

    var stellarPayload: StellarSendPayload? {
        if case let .chain(payload) = self {
            return payload as? StellarSendPayload
        }
        return nil
    }
}
