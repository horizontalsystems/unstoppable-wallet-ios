import BitcoinCore
import Foundation
import MarketKit
import TronKit

public enum FeeData {
    case evm(evmFeeData: EvmFeeData)
    case bitcoin(params: SendParameters)
    case tron(fees: [Fee])
    case zcash(fee: Decimal?)
    case aa(amount: Decimal, token: Token, sponsored: Bool)
    /// A chain plugin's fee data: the plugin's fee settings screen matches its own payload type.
    case chain(any ChainFeePayload)

    var gasLimit: Int? {
        switch self {
        case let .evm(evmFeeData): return evmFeeData.gasLimit
        default: return nil
        }
    }
}
