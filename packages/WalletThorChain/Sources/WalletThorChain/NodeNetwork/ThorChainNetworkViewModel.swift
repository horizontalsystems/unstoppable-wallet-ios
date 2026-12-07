import Combine
import Foundation
import MarketKit
import RxSwift
import ThorChainKit
import WalletCore

final class ThorChainNetworkViewModel: ObservableObject {
    let blockchain: Blockchain
    private let endpointManager: ThorChainEndpointManager
    private let disposeBag = DisposeBag()

    @Published private(set) var endpointFamilies = [ThorChainKit.EndpointFamilyDescriptor]()
    @Published var selectedEndpointFamilyId: String?
    @Published private(set) var currentEndpointFamilyId: String?

    init(blockchain: Blockchain, endpointManager: ThorChainEndpointManager) {
        self.blockchain = blockchain
        self.endpointManager = endpointManager

        endpointManager.endpointObservable
            .subscribeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe(onNext: { [weak self] in
                DispatchQueue.main.async { [weak self] in self?.sync() }
            })
            .disposed(by: disposeBag)

        sync()
    }

    var saveEnabled: Bool {
        selectedEndpointFamilyId != currentEndpointFamilyId
    }

    func save() {
        guard let selectedEndpointFamilyId,
              let endpointFamily = endpointFamilies.first(where: { $0.id == selectedEndpointFamilyId })
        else {
            return
        }

        try? endpointManager.setCurrent(endpointFamily: endpointFamily)
    }

    private func sync() {
        endpointFamilies = (try? endpointManager.endpointFamilies()) ?? []
        currentEndpointFamilyId = try? endpointManager.endpointFamily().id
        selectedEndpointFamilyId = currentEndpointFamilyId
    }
}
