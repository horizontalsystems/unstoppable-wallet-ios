import BigInt
import EvmKit
#if canImport(ZODLSwiftWalletSDK)
    import ZODLSwiftWalletSDK
#endif

public enum InitialTransactionSettings {
    case evm(gasPrice: GasPrice?, nonce: Int?)
    case aa(maxFeePerGas: BigUInt?, maxPriorityFeePerGas: BigUInt?, nonce: BigUInt?)
    #if canImport(ZODLSwiftWalletSDK)
        case zcash(zip317MarginalFee: Zatoshi?)
    #endif
}
