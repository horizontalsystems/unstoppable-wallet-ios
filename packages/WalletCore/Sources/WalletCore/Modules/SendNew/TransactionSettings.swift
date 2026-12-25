import BigInt
import EvmKit

public enum TransactionSettings {
    case evm(gasPriceData: GasPriceData, nonce: Int?)
    case bitcoin(satoshiPerByte: Int)
    case bitcoinResend(minFee: Int, recommendedFee: Int? = nil)
    case aa(maxFeePerGas: BigUInt, maxPriorityFeePerGas: BigUInt, nonce: BigUInt)
    /// A chain plugin's fee setting: the plugin's send handler matches its own payload type.
    case chain(any ChainTransactionSettingsPayload)

    var gasPriceData: GasPriceData? {
        switch self {
        case let .evm(gasPriceData, _): return gasPriceData
        default: return nil
        }
    }

    var nonce: Int? {
        switch self {
        case let .evm(_, nonce): return nonce
        default: return nil
        }
    }

    var satoshiPerByte: Int? {
        switch self {
        case let .bitcoin(satoshiPerByte): return satoshiPerByte
        case let .chain(payload): return (payload as? UtxoFeeRatePayload)?.satoshiPerByte
        default: return nil
        }
    }
}
