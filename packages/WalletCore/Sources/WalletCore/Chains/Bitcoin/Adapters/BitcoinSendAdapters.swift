import BitcoinCore
import Foundation
import HsToolKit
import MarketKit
import RxSwift

protocol IHDDepositAdapter: IDepositAdapter {
    func usedAddresses(change: Bool) -> [UsedAddress]
}

protocol ISendBitcoinAdapter {
    var blockchainType: BlockchainType { get }
    var balanceData: BalanceData { get }
    func availableBalance(params: SendParameters) -> Decimal
    func maximumSendAmount(pluginData: [UInt8: IBitcoinPluginData]) -> Decimal?
    func minimumSendAmount(params: SendParameters) -> Decimal
    func validate(address: String, pluginData: [UInt8: IPluginData]) throws
    /// Empty when the outputs cannot be read: callers that must tell "none" from "unreadable" use `unspentOutputsResult(filters:)`.
    func unspentOutputs(filters: UtxoFilters) -> [UnspentOutputInfo]
    func unspentOutputsResult(filters: UtxoFilters) throws -> [UnspentOutputInfo]
    func sendInfo(params: SendParameters) throws -> SendInfo
    func sendSingle(params: SendParameters, logger: HsToolKit.Logger) -> Single<Void>
    func convertToSatoshi(value: Decimal) -> Int
    func convertToKitSortMode(sort: TransactionDataSortMode) -> TransactionDataSortType
}

struct SendInfo {
    static let empty: Self = .init(unspentOutputs: [], fee: 0, changeValue: nil, changeAddress: nil)

    let unspentOutputs: [UnspentOutputInfo]
    let fee: Decimal
    let changeValue: Decimal?
    let changeAddress: String?
}

protocol IFeeRateProvider {
    func feeRates() async throws -> FeeRateProvider.FeeRates
}
