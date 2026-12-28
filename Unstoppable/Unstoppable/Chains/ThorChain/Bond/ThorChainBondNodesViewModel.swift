import Combine
import Foundation
import WalletCore
import WalletThorChain

/// The nodes listed on RUNEBond: those whose operators look for bond providers.
@MainActor
final class ThorChainBondNodesViewModel: ObservableObject {
    private let service: ThorChainBondService
    private var loadTask: Task<Void, Never>?

    @Published private(set) var loadState: ThorChainBondLoadState = .loading
    /// In RUNEBond's own order.
    @Published private(set) var viewItems = [ViewItem]()

    init(service: ThorChainBondService) {
        self.service = service
        load(refresh: false)
    }

    deinit {
        loadTask?.cancel()
    }

    func onRetry() {
        load(refresh: true)
    }

    private func load(refresh: Bool) {
        loadTask?.cancel()
        loadState = .loading

        loadTask = Task { [weak self, service] in
            let nodes = try? await service.runebond.listedNodes(refresh: refresh)

            guard !Task.isCancelled else {
                return
            }

            self?.handle(nodes: nodes)
        }
    }

    private func handle(nodes: [RunebondNode]?) {
        guard let nodes else {
            loadState = .failed
            return
        }

        viewItems = nodes.map {
            let minBond = ThorChainBondFormat.amount($0.minBond, token: service.token)

            return ViewItem(
                nodeAddress: $0.nodeAddress,
                // a full address would wrap and push the row out of line with the named ones
                title: $0.name ?? $0.nodeAddress.shortened,
                subtitle: "thorchain.bond.nodes.item".localized(ThorChainBondFormat.percent($0.feePercent), minBond),
                logoUrl: $0.logoUrl
            )
        }
        loadState = .loaded
    }
}

extension ThorChainBondNodesViewModel {
    struct ViewItem: Hashable {
        let nodeAddress: String
        let title: String
        let subtitle: String
        let logoUrl: String?
    }
}
