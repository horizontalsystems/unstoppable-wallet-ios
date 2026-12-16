import Foundation
import RxRelay
import RxSwift

public class PoolGroup {
    private let pools: [Pool]
    private let disposeBag = DisposeBag()

    private let syncingRelay = PublishRelay<Bool>()
    public private(set) var syncing = false {
        didSet {
            if oldValue != syncing {
                syncingRelay.accept(syncing)
            }
        }
    }

    public init(pools: [Pool]) {
        self.pools = pools

        Observable.merge(pools.map(\.syncingObservable))
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe(onNext: { [weak self] _ in
                self?.syncState()
            })
            .disposed(by: disposeBag)

        syncState()
    }

    private func syncState() {
        for pool in pools {
            if pool.syncing {
                syncing = true
                return
            }
        }

        syncing = false
    }
}

public extension PoolGroup {
    var syncingObservable: Observable<Bool> {
        syncingRelay.asObservable()
    }

    var invalidatedObservable: Observable<Void> {
        Observable.merge(pools.map(\.invalidatedObservable))
    }

    var itemsUpdatedObservable: Observable<[TransactionItem]> {
        Observable.merge(pools.map(\.itemsUpdatedObservable))
    }

    func itemsSingle(count: Int) -> Single<[TransactionItem]> {
        itemsResultSingle(count: count).map(\.items)
    }

    /// A failing pool contributes the rows it had loaded before and stays invalidated, so the next load retries it;
    /// `partial` is true then. The load fails only when every pool fails.
    func itemsResultSingle(count: Int) -> Single<(items: [TransactionItem], partial: Bool)> {
        let singles = pools.map { pool in
            pool.itemsSingle(count: count)
                .subscribeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
                .map { PoolLoad.loaded(items: $0) }
                .catchError { error in
                    .just(.failed(error: error, loadedItems: pool.loadedItems))
                }
        }

        return Single.zip(singles)
            .flatMap { loads in
                let errors = loads.compactMap(\.error)

                if !loads.isEmpty, errors.count == loads.count, let error = errors.first {
                    return .error(error)
                }

                let allItems = loads.flatMap(\.items)
                return .just((items: Array(allItems.sorted().prefix(count)), partial: !errors.isEmpty))
            }
    }
}

private enum PoolLoad {
    case loaded(items: [TransactionItem])
    case failed(error: Error, loadedItems: [TransactionItem])

    var items: [TransactionItem] {
        switch self {
        case let .loaded(items): return items
        case let .failed(_, loadedItems): return loadedItems
        }
    }

    var error: Error? {
        switch self {
        case .loaded: return nil
        case let .failed(error, _): return error
        }
    }
}
