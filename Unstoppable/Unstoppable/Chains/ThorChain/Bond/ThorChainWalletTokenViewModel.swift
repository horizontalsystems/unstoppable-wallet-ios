import Combine
import Foundation
import RxSwift
import WalletCore
import WalletThorChain

@MainActor
final class ThorChainWalletTokenViewModel: ObservableObject {
    private let balanceHiddenManager = Core.shared.balanceHiddenManager
    private let service: ThorChainBondService

    private var cancellables = Set<AnyCancellable>()
    private let disposeBag = DisposeBag()

    /// nil while the nodes that list the wallet have never been read: zero would say nothing is bonded
    @Published private(set) var bonded: Decimal?
    @Published private(set) var balanceHidden: Bool

    init(service: ThorChainBondService) {
        self.service = service
        balanceHidden = balanceHiddenManager.balanceHidden

        service.bondsPublisher
            .map { _ in () }
            .merge(with: service.bondsKnownPublisher.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &cancellables)

        balanceHiddenManager.balanceHiddenObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in
                self?.balanceHidden = $0
            })
            .disposed(by: disposeBag)

        sync()
    }

    private func sync() {
        // in this order: the list is out before it is said to be known
        let known = service.bondsKnown
        bonded = ThorChainBondAmounts.total(bonds: service.bonds, known: known)
    }
}
