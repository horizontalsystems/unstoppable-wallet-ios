import Alamofire
import BigInt
import Combine
import EvmKit
import GRDB
import HsToolKit
import MarketKit
import RxSwift
import TronKit
import UIKit
import UniswapKit

public protocol IWidgetRefresher {
    func refreshAll()
    func refreshWatchlist()
}

public protocol IBaseAdapter: AnyObject {
    var isMainNet: Bool { get }
}

public protocol IAdapter: AnyObject {
    func start()
    func stop()
    func refresh()

    var statusInfo: [(String, Any)] { get }
    var debugInfo: String { get }
}

public protocol IBalanceAdapter: IBaseAdapter {
    var balanceState: AdapterState { get }
    var balanceStateUpdatedObservable: Observable<AdapterState> { get }
    var spendMode: BalanceAdapterSpendMode { get }
    var balanceData: BalanceData { get }
    var balanceDataUpdatedObservable: Observable<BalanceData> { get }
    var caution: CautionNew? { get }
    var cautionUpdatedObservable: Observable<CautionNew?> { get }
}

public extension IBalanceAdapter {
    var caution: CautionNew? {
        nil
    }

    var cautionUpdatedObservable: Observable<CautionNew?> {
        .just(nil)
    }

    var spendMode: BalanceAdapterSpendMode {
        .fromBalanceState
    }
}

public enum BalanceAdapterSpendMode {
    case fromBalanceState
    case allowedWhenSyncing

    func spendAllowed(state: AdapterState) -> Bool {
        switch self {
        case .fromBalanceState:
            state.isSynced
        case .allowedWhenSyncing:
            state.isSynced || state.syncing
        }
    }
}

public protocol IDepositAdapter: IBaseAdapter {
    var receiveAddress: DepositAddress { get }
    /// The current status. It must match the latest value `receiveAddressPublisher` emitted: the receive screen
    /// re-reads it on every emission instead of using the emitted value.
    var receiveAddressStatus: DataStatus<DepositAddress> { get }
    var receiveAddressPublisher: AnyPublisher<DataStatus<DepositAddress>, Never> { get }
}

public extension IDepositAdapter {
    var receiveAddressStatus: DataStatus<DepositAddress> {
        .completed(receiveAddress)
    }

    var receiveAddressPublisher: AnyPublisher<DataStatus<DepositAddress>, Never> {
        Just(receiveAddressStatus).eraseToAnyPublisher()
    }

    func usedAddresses(change _: Bool) -> [UsedAddress] {
        []
    }
}

public protocol ITransactionsAdapter {
    var syncing: Bool { get }
    var syncingObservable: Observable<Void> { get }
    var lastBlockInfo: LastBlockInfo? { get }
    var lastBlockUpdatedObservable: Observable<Void> { get }
    var explorerTitle: String { get }
    var additionalTokenQueries: [TokenQuery] { get }
    func explorerUrl(transactionHash: String) -> String?
    func transactionsObservable(token: MarketKit.Token?, filter: TransactionTypeFilter, address: String?) -> Observable<[TransactionRecord]>
    func transactionsSingle(paginationData: String?, token: MarketKit.Token?, filter: TransactionTypeFilter, address: String?, limit: Int) -> Single<[TransactionRecord]>
    func allTransactionsAfter(paginationData: String?) -> Single<[TransactionRecord]>
    func rawTransaction(hash: String) -> String?
}

protocol ISendEthereumAdapter {
    var evmKitWrapper: EvmKitWrapper { get }
    var balanceData: BalanceData { get }
    func transactionData(amount: BigUInt, address: EvmKit.Address) -> TransactionData
}

public protocol ISendTronAdapter {
    var tronKitWrapper: TronKitWrapper { get }
    var balanceData: BalanceData { get }
    func contract(amount: BigUInt, address: TronKit.Address, memo: String?) -> TronKit.Contract
    func accountActive(address: TronKit.Address) async -> Bool
}

protocol IAllowanceAdapter {
    var pendingTransactions: [TransactionRecord] { get throws }
    func allowance(spenderAddress: Address, defaultBlockParameter: BlockParameter) async throws -> Decimal
}

enum BlockParameter {
    case blockNumber(value: Int)
    case earliest
    case latest
    case pending
}

protocol IApproveDataProvider {
    func approveSendData(token: MarketKit.Token, spenderAddress: Address, amount: BigUInt) throws -> SendData
}

protocol IAppManager {
    var didBecomeActiveObservable: Observable<Void> { get }
    var willEnterForegroundObservable: Observable<Void> { get }
}

protocol Warning {
    var titledCaution: TitledCaution { get }
    var caution: CautionNew { get }
}

extension Warning {
    var titledCaution: TitledCaution {
        TitledCaution(title: "", text: "", type: .warning)
    }

    var caution: CautionNew {
        let caution = titledCaution
        return .init(title: caution.title, text: caution.text, type: caution.type)
    }
}

protocol IErrorService: AnyObject {
    var error: Error? { get }
    var errorObservable: Observable<Error?> { get }
}

protocol IDynamicHeightCellDelegate: AnyObject {
    func onChangeHeight()
}
