import MarketKit
import WalletCore

/// A Zano transfer: `feeToken` is `token` for native ZANO, and native ZANO for a confidential asset.
struct ZanoSendPayload: ChainSendPayload {
    let token: Token
    let feeToken: Token
    let amount: ZanoSendAmount
    let address: String
    let memo: String?
}

extension SendData {
    static func zano(token: Token, amount: ZanoSendAmount, address: String, memo: String?) -> SendData {
        .chain(ZanoSendPayload(token: token, feeToken: token, amount: amount, address: address, memo: memo))
    }

    static func zanoAsset(token: Token, baseToken: Token, amount: ZanoSendAmount, address: String, memo: String?) -> SendData {
        .chain(ZanoSendPayload(token: token, feeToken: baseToken, amount: amount, address: address, memo: memo))
    }

    var zanoPayload: ZanoSendPayload? {
        if case let .chain(payload) = self {
            return payload as? ZanoSendPayload
        }
        return nil
    }
}
