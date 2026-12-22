import Combine
import Foundation
import MarketKit
import WalletCore
import WalletMonero

@MainActor
final class MoneroNetworkViewModel: ObservableObject {
    let blockchain: Blockchain
    /// The view passes it to the add-node screen.
    let service: MoneroNodeSettingsService
    private var cancellables = Set<AnyCancellable>()

    @Published private(set) var defaultItems: [NodeItem] = []
    @Published private(set) var customItems: [NodeItem] = []
    @Published private(set) var saveEnabled = false
    @Published private(set) var pingStates: [String: PingState] = [:]

    /// Draft state, like the node selection: nothing is persisted or applied until save().
    /// The close button just dismisses the screen, so it must not leave side effects behind.
    @Published var autoSelectEnabled: Bool {
        didSet {
            updateSaveEnabled()
        }
    }

    /// The draft node and its trust flag.
    private(set) var selectedNode: MoneroNodeItem
    private(set) var selectedIsTrusted: Bool

    private var lastReport: MoneroNodePingReport?
    private var pingTask: Task<Void, Never>?

    init(blockchain: Blockchain, service: MoneroNodeSettingsService) {
        self.blockchain = blockchain
        self.service = service

        let currentNode = service.currentNode
        selectedNode = currentNode
        selectedIsTrusted = currentNode.isTrusted
        autoSelectEnabled = service.autoSelectEnabled

        service.nodesUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.handleNodesUpdated()
                self?.refreshPings()
            }
            .store(in: &cancellables)

        syncItems()
        refreshPings()
    }

    deinit {
        pingTask?.cancel()
    }

    func refreshPings() {
        pingTask?.cancel()

        let (defaultNodes, customNodes) = service.nodes()
        for node in defaultNodes + customNodes {
            pingStates[node.url.absoluteString] = .loading
        }

        pingTask = Task { [weak self, service] in
            let report = await service.ping()
            self?.apply(report: report)
        }
    }

    private func apply(report: MoneroNodePingReport) {
        // A newer refresh, or the screen closing, cancelled this round: its results are discarded.
        guard !Task.isCancelled else {
            return
        }

        for ping in report.pings {
            pingStates[ping.url.absoluteString] = PingState(ping.status)
        }

        lastReport = report

        // Persisted setting, not the draft toggle: refresh only re-applies a choice
        // the user has already saved.
        if service.autoSelectEnabled {
            applyFastest(report: report)
        }
    }

    /// Auto-select applies immediately (with the manager's height-lag and hysteresis rules);
    /// a switch recreates the adapters, so a running wallet reconnects to the winner.
    private func applyFastest(report: MoneroNodePingReport?) {
        guard let report, let node = service.applyFastest(report: report) else {
            return
        }

        selectedNode = node
        selectedIsTrusted = node.isTrusted
        handleNodesUpdated()
    }

    private func handleNodesUpdated() {
        let (defaultNodes, customNodes) = service.nodes()
        let allNodes = defaultNodes + customNodes

        // If the locally selected node was deleted, reset selection to the current one
        if !allNodes.contains(where: { $0.url == selectedNode.url }) {
            selectedNode = service.currentNode
            selectedIsTrusted = selectedNode.isTrusted
        }

        syncItems()
        updateSaveEnabled()
    }

    private func syncItems() {
        let (defaultNodes, customNodes) = service.nodes()
        defaultItems = defaultNodes.map { nodeItem(node: $0) }
        customItems = customNodes.map { nodeItem(node: $0) }
    }

    private func nodeItem(node: MoneroNodeItem) -> NodeItem {
        NodeItem(node: node, selected: node.url == selectedNode.url)
    }

    private func updateSaveEnabled() {
        let current = service.currentNode
        saveEnabled = selectedNode.url != current.url
            || selectedIsTrusted != current.isTrusted
            || autoSelectEnabled != service.autoSelectEnabled
    }
}

extension MoneroNetworkViewModel {
    func selectNode(_ item: NodeItem, isTrusted: Bool) {
        selectedNode = item.node
        selectedIsTrusted = isTrusted

        syncItems()
        updateSaveEnabled()
    }

    func removeCustomNode(_ item: NodeItem) {
        stat(page: .blockchainSettingsMonero, event: .deleteCustomMoneroNode)
        service.delete(node: item.node)
    }

    func save() {
        service.set(autoSelectEnabled: autoSelectEnabled)

        if autoSelectEnabled {
            // Auto-select owns the node choice from now on; a manual pick made before the
            // toggle was flipped is superseded by the fastest-node result.
            applyFastest(report: lastReport)
        } else {
            let current = service.currentNode

            // Only persist an actual change: setCurrent recreates the adapters, which tears
            // down and reconnects a running wallet.
            if selectedNode.url != current.url || selectedIsTrusted != current.isTrusted {
                stat(page: .blockchainSettingsMonero, event: .switchMoneroNode)
                service.setCurrent(node: selectedNode, isTrusted: selectedIsTrusted)
            }
        }
    }
}

extension MoneroNetworkViewModel {
    enum PingState {
        case loading
        case unreachable
        case reachable(text: String, level: Level)

        enum Level {
            case good, medium, slow
        }

        init(_ status: MoneroNodePing.Status) {
            switch status {
            case .unreachable:
                self = .unreachable
            case let .reachable(milliseconds, speed):
                let level: Level
                switch speed {
                case .good: level = .good
                case .medium: level = .medium
                case .slow: level = .slow
                }

                self = .reachable(text: "\(milliseconds) ms", level: level)
            }
        }
    }

    struct NodeItem: Identifiable {
        let node: MoneroNodeItem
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

        var isTrusted: Bool {
            node.isTrusted
        }
    }
}
