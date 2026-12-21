import Combine
import WalletZano

@MainActor
final class ZanoWalletTokenViewModel: ObservableObject {
    private let service: ZanoTokenPageService

    @Published private(set) var birthdayHeight: Int

    init(service: ZanoTokenPageService) {
        self.service = service

        // A wallet enabled without a stored height still syncs from somewhere (the kit takes 0);
        // showing that height keeps the rescan entry point reachable for it.
        birthdayHeight = service.birthdayHeight ?? 0
    }
}

extension ZanoWalletTokenViewModel {
    /// Saves the new height and rescans from it: the kit and its adapters are recreated.
    func onChange(birthdayHeight: Int) {
        service.set(birthdayHeight: birthdayHeight)
        self.birthdayHeight = birthdayHeight
    }
}
