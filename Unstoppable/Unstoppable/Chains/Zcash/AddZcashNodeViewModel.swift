import Combine
import Foundation
import WalletCore
import WalletZcash

@MainActor
final class AddZcashNodeViewModel: ObservableObject {
    private let service: ZcashNodeSettingsService

    @Published var address: String = "" {
        didSet {
            if oldValue != address {
                cautionState = .none
            }
        }
    }

    @Published private(set) var cautionState: CautionState = .none

    private let finishSubject = PassthroughSubject<Void, Never>()

    init(service: ZcashNodeSettingsService) {
        self.service = service
    }

    var finishPublisher: AnyPublisher<Void, Never> {
        finishSubject.eraseToAnyPublisher()
    }

    func onTapAdd() {
        switch service.add(urlString: address) {
        case .invalidUrl:
            cautionState = .caution(Caution(text: "add_zcash_node.error.invalid_url".localized, type: .error))
        case .exists:
            cautionState = .caution(Caution(text: "add_zcash_node.warning.url_exists".localized, type: .warning))
        case let .failed(text):
            cautionState = .caution(Caution(text: text, type: .error))
        case .added:
            stat(page: .blockchainSettingsZcashAdd, event: .addZcashNode)
            finishSubject.send()
        }
    }
}
