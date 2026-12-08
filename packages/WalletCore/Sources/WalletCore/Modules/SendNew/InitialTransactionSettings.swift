import BigInt
import EvmKit
import ZODLSwiftWalletSDK

public enum InitialTransactionSettings {
    case evm(gasPrice: GasPrice?, nonce: Int?)
    case aa(maxFeePerGas: BigUInt?, maxPriorityFeePerGas: BigUInt?, nonce: BigUInt?)
    case zcash(zip317MarginalFee: Zatoshi?)
    case chain(any ChainInitialTransactionSettingsPayload)
}
