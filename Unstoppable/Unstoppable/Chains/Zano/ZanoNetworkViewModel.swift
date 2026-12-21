import Combine
import Foundation
import MarketKit
import WalletCore
import WalletZano

@MainActor
final class ZanoNetworkViewModel: ObservableObject {
    let blockchain: Blockchain
    /// The view passes it to the add-node screen.
    let service: ZanoNodeSettingsService
    private var cancellables = Set<AnyCancellable>()

    @Published private(set) var defaultItems: [NodeItem] = []
    @Published private(set) var customItems: [NodeItem] = []
    @Published private(set) var saveEnabled = false

    private var selectedNodeUrl: URL

    init(blockchain: Blockchain, service: ZanoNodeSettingsService) {
        self.blockchain = blockchain
        self.service = service

        selectedNodeUrl = service.currentNode.url

        service.nodesUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handleNodesUpdated() }
            .store(in: &cancellables)

        syncItems()
    }

    private func handleNodesUpdated() {
        let (defaultNodes, customNodes) = service.nodes()
        let allNodes = defaultNodes + customNodes

        if !allNodes.contains(where: { $0.url == selectedNodeUrl }) {
            selectedNodeUrl = service.currentNode.url
        }

        defaultItems = defaultNodes.map { nodeItem(node: $0) }
        customItems = customNodes.map { nodeItem(node: $0) }
        updateSaveEnabled()
    }

    private func syncItems() {
        let (defaultNodes, customNodes) = service.nodes()
        defaultItems = defaultNodes.map { nodeItem(node: $0) }
        customItems = customNodes.map { nodeItem(node: $0) }
    }

    private func nodeItem(node: ZanoNode) -> NodeItem {
        NodeItem(node: node, selected: node.url == selectedNodeUrl)
    }

    private func updateSaveEnabled() {
        saveEnabled = selectedNodeUrl != service.currentNode.url
    }
}

extension ZanoNetworkViewModel {
    func selectNode(_ item: NodeItem) {
        selectedNodeUrl = item.node.url

        let (defaultNodes, customNodes) = service.nodes()
        defaultItems = defaultNodes.map { nodeItem(node: $0) }
        customItems = customNodes.map { nodeItem(node: $0) }
        updateSaveEnabled()
    }

    func removeCustomNode(_ item: NodeItem) {
        stat(page: .blockchainSettingsZano, event: .deleteCustomZanoNode)
        service.delete(node: item.node)
    }

    func save() {
        let (defaultNodes, customNodes) = service.nodes()

        guard let node = (defaultNodes + customNodes).first(where: { $0.url == selectedNodeUrl }) else {
            return
        }

        stat(page: .blockchainSettingsZano, event: .switchZanoNode)
        service.setCurrent(node: node)
    }
}

extension ZanoNetworkViewModel {
    struct NodeItem: Identifiable {
        let node: ZanoNode
        let selected: Bool

        var id: String {
            node.url.absoluteString
        }

        var name: String {
            node.name
        }

        var url: String {
            node.url.absoluteString
        }
    }
}
