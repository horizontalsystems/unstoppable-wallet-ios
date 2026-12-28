import Combine
import Foundation
import RxSwift
import WalletBitcoin
import WalletCore

class BitcoinWalletTokenViewModel: ObservableObject {
    private let balanceHiddenManager = Core.shared.balanceHiddenManager
    private let service: BitcoinTokenPageService
    private var cancellables = Set<AnyCancellable>()
    private let disposeBag = DisposeBag()

    @Published var balance: BitcoinBalanceSnapshot
    @Published var balanceHidden: Bool

    init(service: BitcoinTokenPageService) {
        self.service = service
        balance = service.balance
        balanceHidden = balanceHiddenManager.balanceHidden

        service.balancePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.balance = $0 }
            .store(in: &cancellables)

        // The publisher has no replay: an update between the first read and the subscription is otherwise missed.
        balance = service.balance

        balanceHiddenManager.balanceHiddenObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in
                self?.balanceHidden = $0
            })
            .disposed(by: disposeBag)
    }
}
