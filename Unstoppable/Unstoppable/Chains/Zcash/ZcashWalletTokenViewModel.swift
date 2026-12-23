import Combine
import Foundation
import RxSwift
import WalletCore
import WalletZcash

@MainActor
final class ZcashWalletTokenViewModel: ObservableObject {
    private let balanceHiddenManager = Core.shared.balanceHiddenManager

    private var cancellables = Set<AnyCancellable>()
    private let disposeBag = DisposeBag()

    let wallet: Wallet
    let service: ZcashTokenPageService

    @Published private(set) var balance: ZcashBalanceSnapshot
    @Published private(set) var balanceHidden: Bool
    @Published private(set) var birthdayHeight: Int
    @Published private(set) var ironwoodActive: Bool
    @Published private(set) var fundsSpendable: Bool

    init(wallet: Wallet, service: ZcashTokenPageService) {
        self.wallet = wallet
        self.service = service
        balance = service.balance
        balanceHidden = balanceHiddenManager.balanceHidden
        birthdayHeight = service.birthdayHeight
        ironwoodActive = service.ironwoodActive
        fundsSpendable = service.fundsSpendable

        service.balancePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.balance = $0 }
            .store(in: &cancellables)

        balanceHiddenManager.balanceHiddenObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in
                self?.balanceHidden = $0
            })
            .disposed(by: disposeBag)

        service.stateUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncState() }
            .store(in: &cancellables)
    }

    /// The SDK may move a new wallet's birthday to a checkpoint of its own after prepare.
    private func syncState() {
        ironwoodActive = service.ironwoodActive
        fundsSpendable = service.fundsSpendable
        birthdayHeight = service.birthdayHeight
    }

    private func finish(result: ZcashRescanResult, birthdayHeight: Int) {
        switch result {
        case .done:
            self.birthdayHeight = birthdayHeight
        case let .failed(text):
            HudHelper.instance.show(banner: .error(string: text))
        case .unavailable:
            break
        }
    }
}

extension ZcashWalletTokenViewModel {
    func onChange(birthdayHeight: Int) {
        // Single-flight lives in the service: a second rescan of the wallet while one runs, from this page or a
        // reopened one, returns `.unavailable` and changes nothing.
        // Not stored and not cancelled with the page: the rescan must finish (wipe, save, recreate) even when the page
        // closes; `finish` then only runs for a live view model.
        Task { [weak self, service] in
            let result = await service.rescan(birthdayHeight: birthdayHeight)
            self?.finish(result: result, birthdayHeight: birthdayHeight)
        }
    }
}
