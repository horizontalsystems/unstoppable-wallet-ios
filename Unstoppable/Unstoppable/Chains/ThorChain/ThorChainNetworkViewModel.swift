import Combine
import Foundation
import MarketKit
import WalletThorChain

@MainActor
final class ThorChainNetworkViewModel: ObservableObject {
    let blockchain: Blockchain
    private let endpointSelection: ThorChainEndpointSelection
    private var cancellables = Set<AnyCancellable>()

    @Published private(set) var endpointFamilies = [ThorChainEndpointFamilyInfo]()
    @Published var selectedEndpointFamilyId: String?
    @Published private(set) var currentEndpointFamilyId: String?

    init(blockchain: Blockchain, endpointSelection: ThorChainEndpointSelection) {
        self.blockchain = blockchain
        self.endpointSelection = endpointSelection

        endpointSelection.changedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &cancellables)

        sync()
    }

    var saveEnabled: Bool {
        selectedEndpointFamilyId != currentEndpointFamilyId
    }

    func save() {
        guard let selectedEndpointFamilyId else {
            return
        }

        try? endpointSelection.select(familyId: selectedEndpointFamilyId)
    }

    private func sync() {
        endpointFamilies = endpointSelection.families()
        currentEndpointFamilyId = endpointSelection.currentFamilyId()
        selectedEndpointFamilyId = currentEndpointFamilyId
    }
}
