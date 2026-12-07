import MarketKit
import ThorChainKit
import WalletCore

/// A THORChain or Maya transfer: `token` is what gets sent, `memo` rides along on-chain.
struct ThorChainSendPayload: ChainSendPayload {
    let token: Token
    let amount: ThorChainKit.SendAmount
    let recipient: ThorChainKit.Address
    let memo: String?
}

extension SendData {
    static func thorChain(token: Token, amount: ThorChainKit.SendAmount, recipient: ThorChainKit.Address, memo: String?) -> SendData {
        .chain(ThorChainSendPayload(token: token, amount: amount, recipient: recipient, memo: memo))
    }

    var thorChainPayload: ThorChainSendPayload? {
        if case let .chain(payload) = self {
            return payload as? ThorChainSendPayload
        }
        return nil
    }
}
