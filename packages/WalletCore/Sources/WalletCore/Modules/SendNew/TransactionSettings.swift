import BigInt
import EvmKit
#if canImport(MoneroKit)
    import MoneroKit
#endif
#if canImport(ZODLSwiftWalletSDK)
    import ZODLSwiftWalletSDK
#endif

public enum TransactionSettings {
    case evm(gasPriceData: GasPriceData, nonce: Int?)
    case bitcoin(satoshiPerByte: Int)
    case bitcoinResend(minFee: Int, recommendedFee: Int? = nil)
#if canImport(MoneroKit)
        case monero(priority: MoneroKit.SendPriority)
    #endif
    case aa(maxFeePerGas: BigUInt, maxPriorityFeePerGas: BigUInt, nonce: BigUInt)
#if canImport(ZODLSwiftWalletSDK)
        case zcash(zip317MarginalFee: Zatoshi)
    #endif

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
        default: return nil
        }
    }

    #if canImport(MoneroKit)
        var moneroPriority: MoneroKit.SendPriority? {
            switch self {
            case let .monero(priority): return priority
            default: return nil
            }
        }
    #endif

    #if canImport(ZODLSwiftWalletSDK)
        var zcashZip317MarginalFee: Zatoshi? {
            switch self {
            case let .zcash(zip317MarginalFee): return zip317MarginalFee
            default: return nil
            }
        }
    #endif
}
