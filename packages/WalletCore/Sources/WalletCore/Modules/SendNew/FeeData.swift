import BitcoinCore
import Foundation
import MarketKit
import TronKit

public enum FeeData {
    case evm(evmFeeData: EvmFeeData)
    case bitcoin(params: SendParameters)
    #if canImport(MoneroKit)
        case monero(amount: MoneroSendAmount, address: String)
    #endif
    case tron(fees: [Fee])
    case zcash(fee: Decimal?)
    case aa(amount: Decimal, token: Token, sponsored: Bool)

    var gasLimit: Int? {
        switch self {
        case let .evm(evmFeeData): return evmFeeData.gasLimit
        default: return nil
        }
    }
}
