import WalletCore

struct TonConnectSendPayload: ChainSendPayload {
    let request: TonConnectSendTransactionRequest
}

extension SendData {
    static func tonConnect(request: TonConnectSendTransactionRequest) -> SendData {
        .chain(TonConnectSendPayload(request: request))
    }

    var tonConnectPayload: TonConnectSendPayload? {
        if case let .chain(payload) = self {
            return payload as? TonConnectSendPayload
        }
        return nil
    }
}
