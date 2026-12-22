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
    @Published private(set) var selectedEndpointFamilyId: String?
    @Published private(set) var currentEndpointFamilyId: String?

    @Published private(set) var autoSelectAvailable = false
    /// The effective Auto-Select value the pending toggle is compared with to decide what Save changes
    private var savedAutoSelectEnabled = false
    @Published var autoSelectEnabled = false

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
        autoSelectEnabled != savedAutoSelectEnabled || (!autoSelectEnabled && selectedEndpointFamilyId != currentEndpointFamilyId)
    }

    /// Picking a family by hand means leaving Auto-Select; nothing is saved until Save
    func select(familyId: String) {
        selectedEndpointFamilyId = familyId

        if autoSelectEnabled {
            autoSelectEnabled = false
        }
    }

    func save() {
        guard let selectedEndpointFamilyId else {
            return
        }

        try? endpointSelection.save(autoSelectEnabled: autoSelectEnabled, familyId: selectedEndpointFamilyId)
    }

    private func sync() {
        endpointFamilies = endpointSelection.families()
        currentEndpointFamilyId = endpointSelection.currentFamilyId()
        selectedEndpointFamilyId = currentEndpointFamilyId

        autoSelectAvailable = endpointSelection.autoSelectSupported
        let autoSelectEnabled = endpointSelection.autoSelectEnabled()
        savedAutoSelectEnabled = autoSelectEnabled
        self.autoSelectEnabled = autoSelectEnabled
    }
}
