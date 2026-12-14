import Combine
import Foundation
import RxSwift
import WalletCore
import WalletStellar

@MainActor
class StellarWalletTokenViewModel: ObservableObject {
    private let balanceHiddenManager = Core.shared.balanceHiddenManager
    private let service: StellarTokenPageService

    private var cancellables = Set<AnyCancellable>()
    private let disposeBag = DisposeBag()

    @Published var lockInfo: StellarLockInfo?
    @Published var balanceHidden: Bool

    init(service: StellarTokenPageService) {
        self.service = service
        balanceHidden = balanceHiddenManager.balanceHidden

        service.changedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.syncLockInfo()
            }
            .store(in: &cancellables)

        balanceHiddenManager.balanceHiddenObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in
                self?.balanceHidden = $0
            })
            .disposed(by: disposeBag)

        syncLockInfo()
    }

    private func syncLockInfo() {
        lockInfo = service.lockInfo
    }
}
