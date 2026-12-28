import BitcoinCore
import MarketKit
import WalletCore

/// A transfer on a Bitcoin-family chain.
struct BitcoinSendPayload: ChainSendPayload {
    let token: Token
    let params: SendParameters
}

/// The replacement of a pending transaction: a speed-up or a cancellation.
struct BitcoinResendPayload: ChainSendPayload {
    let request: BitcoinResendRequest
}

/// The transfer whose fee the fee settings screen recalculates.
struct BitcoinFeePayload: ChainFeePayload {
    let params: SendParameters
}

/// The fee rate of a transfer or a swap.
struct BitcoinFeeRateSettings: UtxoFeeRatePayload {
    let satoshiPerByte: Int
}

/// The absolute fee of a replacement transaction, in satoshis. No fee rate: a swap must not read it as one.
struct BitcoinResendSettings: ChainTransactionSettingsPayload {
    let minFee: Int
    let recommendedFee: Int?
}

extension SendData {
    static func bitcoin(token: Token, params: SendParameters) -> SendData {
        .chain(BitcoinSendPayload(token: token, params: params))
    }

    static func bitcoinResend(_ request: BitcoinResendRequest) -> SendData {
        .chain(BitcoinResendPayload(request: request))
    }

    var bitcoinPayload: BitcoinSendPayload? {
        if case let .chain(payload) = self {
            return payload as? BitcoinSendPayload
        }
        return nil
    }

    var bitcoinResendPayload: BitcoinResendPayload? {
        if case let .chain(payload) = self {
            return payload as? BitcoinResendPayload
        }
        return nil
    }
}

extension FeeData {
    static func bitcoin(params: SendParameters) -> FeeData {
        .chain(BitcoinFeePayload(params: params))
    }

    var bitcoinPayload: BitcoinFeePayload? {
        if case let .chain(payload) = self {
            return payload as? BitcoinFeePayload
        }
        return nil
    }
}

extension TransactionSettings {
    static func bitcoin(satoshiPerByte: Int) -> TransactionSettings {
        .chain(BitcoinFeeRateSettings(satoshiPerByte: satoshiPerByte))
    }

    static func bitcoinResend(minFee: Int, recommendedFee: Int? = nil) -> TransactionSettings {
        .chain(BitcoinResendSettings(minFee: minFee, recommendedFee: recommendedFee))
    }

    var bitcoinResendSettings: BitcoinResendSettings? {
        if case let .chain(payload) = self {
            return payload as? BitcoinResendSettings
        }
        return nil
    }
}
