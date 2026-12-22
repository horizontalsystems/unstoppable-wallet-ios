import Combine
import Foundation
import WalletCore
import WalletMonero

@MainActor
final class MoneroWalletTokenViewModel: ObservableObject {
    /// The view passes it to the accounts screen.
    let service: MoneroTokenPageService
    private var cancellables = Set<AnyCancellable>()

    @Published private(set) var birthdayHeight: Int
    @Published private(set) var activeAccountTitle: String = ""

    init(service: MoneroTokenPageService) {
        self.service = service

        birthdayHeight = service.birthdayHeight

        syncActiveAccount()

        service.accountsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncActiveAccount()
            }
            .store(in: &cancellables)
    }

    private func syncActiveAccount() {
        let index = service.activeAccountIndex

        if let account = service.accounts.first(where: { $0.index == index }), let label = account.label, !label.isEmpty {
            activeAccountTitle = "\(index). \(label)"
        } else {
            activeAccountTitle = "\(index). " + "monero.account".localized
        }
    }
}

extension MoneroWalletTokenViewModel {
    /// Saves the new height and rescans from it: the wallet's adapter is recreated.
    func onChange(birthdayHeight: Int) {
        service.set(birthdayHeight: birthdayHeight)
        self.birthdayHeight = birthdayHeight
    }
}
