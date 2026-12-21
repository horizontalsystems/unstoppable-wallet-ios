import BigInt
import Combine
import Eip20Kit
import EvmKit
import Foundation
import HsToolKit
import RxSwift

public extension Eip20Kit.Kit {
    internal struct DisposedError: Error {}

    func transactionsSingle(from hash: Data?, limit: Int?) throws -> Single<[FullTransaction]> {
        do {
            return try Single.just(transactions(from: hash, limit: limit))
        } catch {
            return Single.error(error)
        }
    }

    var syncStateObservable: Observable<SyncState> {
        syncStatePublisher.asObservable()
    }

    var transactionsSyncStateObservable: Observable<SyncState> {
        transactionsSyncStatePublisher.asObservable()
    }

    var balanceObservable: Observable<BigUInt> {
        balancePublisher.asObservable()
    }

    var transactionsObservable: Observable<[FullTransaction]> {
        transactionsPublisher.asObservable()
    }

    static func tokenInfoSingle(networkManager: NetworkManager, rpcSource: RpcSource, contractAddress: EvmKit.Address) -> Single<TokenInfo> {
        Single<TokenInfo>.create { observer in
            let task = Task {
                do {
                    let result = try await Self.tokenInfo(networkManager: networkManager, rpcSource: rpcSource, contractAddress: contractAddress)
                    observer(.success(result))
                } catch {
                    observer(.error(error))
                }
            }

            return Disposables.create {
                task.cancel()
            }
        }
    }
}
