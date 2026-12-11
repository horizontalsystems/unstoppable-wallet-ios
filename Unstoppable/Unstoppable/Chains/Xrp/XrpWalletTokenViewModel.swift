import Combine
import Foundation
import RxSwift
import WalletCore
import WalletXrp

/// Native XRP token page: the reserve breakdown (Android `XrpAdapter.reserveInfo`) and the
/// not-activated state of the account, shown as the transaction-list status text (Android
/// `XrpInactiveAccountWarning`); no popup, unlike Tron.
@MainActor
class XrpWalletTokenViewModel: ObservableObject {
    private let balanceHiddenManager = Core.shared.balanceHiddenManager
    private let service: XrpTokenPageService

    private var cancellables = Set<AnyCancellable>()
    private let disposeBag = DisposeBag()

    @Published var reserveInfo: XrpReserveSnapshot?
    @Published var accountActive: Bool
    @Published var balanceHidden: Bool

    init(service: XrpTokenPageService) {
        self.service = service
        accountActive = service.accountActive
        balanceHidden = balanceHiddenManager.balanceHidden

        service.changedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &cancellables)

        balanceHiddenManager.balanceHiddenObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in self?.balanceHidden = $0 })
            .disposed(by: disposeBag)

        sync()
    }

    private func sync() {
        let reserve = service.reserve
        reserveInfo = reserve
        accountActive = reserve != nil
    }
}
