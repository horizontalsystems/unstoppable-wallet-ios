import Combine
import Foundation
import RxSwift
import WalletCore

class ZcashReceiveAddressSelectViewModel: ObservableObject {
    @Published private(set) var viewItems = [ViewItem]()

    init() {
        sync()
    }

    private func sync() {
        viewItems = [
            .init(title: String(localized: "deposit.address_type.unified", bundle: .module), description: String(localized: "deposit.address_type.unified.description", bundle: .module), addressType: .shielded),
            .init(title: String(localized: "deposit.address_type.transparent", bundle: .module), description: String(localized: "deposit.address_type.transparent.description", bundle: .module), addressType: .transparent),
        ]
    }
}

extension ZcashReceiveAddressSelectViewModel {
    struct ViewItem: Hashable, Identifiable {
        var id: String {
            addressType.title
        }

        let title: String
        let description: String
        let addressType: ZcashAdapter.AddressType
    }
}
