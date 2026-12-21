import Combine
import Foundation
import WalletCore
import WalletZano

@MainActor
final class AddZanoNodeViewModel: ObservableObject {
    private let service: ZanoNodeSettingsService

    @Published var url: String = "" {
        didSet {
            if oldValue != url {
                cautionState = .none
            }
        }
    }

    @Published private(set) var cautionState: CautionState = .none

    private let finishSubject = PassthroughSubject<Void, Never>()

    init(service: ZanoNodeSettingsService) {
        self.service = service
    }

    var finishPublisher: AnyPublisher<Void, Never> {
        finishSubject.eraseToAnyPublisher()
    }

    func onTapAdd() {
        switch service.add(urlString: url) {
        case .invalidUrl:
            cautionState = .caution(Caution(text: "add_zano_node.error.invalid_url".localized, type: .error))
        case .exists:
            cautionState = .caution(Caution(text: "add_zano_node.warning.url_exists".localized, type: .warning))
        case .added:
            stat(page: .blockchainSettingsZanoAdd, event: .addZanoNode)
            finishSubject.send()
        }
    }
}
