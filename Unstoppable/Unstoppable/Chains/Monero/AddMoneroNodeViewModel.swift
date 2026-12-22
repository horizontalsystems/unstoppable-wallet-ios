import Combine
import Foundation
import WalletCore
import WalletMonero

@MainActor
final class AddMoneroNodeViewModel: ObservableObject {
    private let service: MoneroNodeSettingsService

    @Published var url: String = "" {
        didSet {
            if oldValue != url {
                urlCautionState = .none
            }
        }
    }

    @Published var login: String = ""
    @Published var password: String = ""
    @Published private(set) var urlCautionState: CautionState = .none

    private let finishSubject = PassthroughSubject<Void, Never>()

    init(service: MoneroNodeSettingsService) {
        self.service = service
    }

    var finishPublisher: AnyPublisher<Void, Never> {
        finishSubject.eraseToAnyPublisher()
    }

    func onTapAdd() {
        switch service.add(urlString: url, login: login, password: password) {
        case .portRequired:
            urlCautionState = .caution(Caution(text: "add_monero_node.error.port_required".localized, type: .error))
        case .invalidUrl:
            urlCautionState = .caution(Caution(text: "add_monero_node.error.invalid_url".localized, type: .error))
        case .exists:
            urlCautionState = .caution(Caution(text: "add_monero_node.warning.url_exists".localized, type: .warning))
        case .added:
            stat(page: .blockchainSettingsMoneroAdd, event: .addMoneroNode)
            finishSubject.send()
        }
    }
}
