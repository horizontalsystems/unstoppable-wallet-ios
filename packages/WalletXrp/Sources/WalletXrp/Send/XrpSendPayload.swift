import MarketKit
import WalletCore

struct XrpSendPayload: ChainSendPayload {
    let token: Token
    let data: XrpSendData
    /// The classic r-address is in `data`; an X-address is resolved by the pre-send handler and its tag lands here.
    let destinationTag: UInt32?
}

extension SendData {
    static func xrp(token: Token, data: XrpSendData, destinationTag: UInt32?) -> SendData {
        .chain(XrpSendPayload(token: token, data: data, destinationTag: destinationTag))
    }

    var xrpPayload: XrpSendPayload? {
        if case let .chain(payload) = self {
            return payload as? XrpSendPayload
        }
        return nil
    }
}
