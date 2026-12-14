import MarketKit
import StellarKit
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

    /// The `changeTrust` with no limit that creates the trustline of `asset`: the activation of the Receive screen and
    /// of the swap's pre-swap step.
    static func stellarTrustlineActivation(asset: StellarKit.Asset, token: Token) -> SendData {
        .stellar(data: .changeTrust(asset: asset, limit: StellarAdapter.maxValue), token: token, memo: nil)
    }

    var stellarPayload: StellarSendPayload? {
        if case let .chain(payload) = self {
            return payload as? StellarSendPayload
        }
        return nil
    }
}
