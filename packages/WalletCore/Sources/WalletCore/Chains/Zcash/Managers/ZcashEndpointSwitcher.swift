import Combine
import Foundation
import MarketKit
import ZODLSwiftWalletSDK

/// Applies the selected lightwalletd endpoint to the live Zcash adapters.
class ZcashEndpointSwitcher {
    private enum ValidationError: Error {
        case noActiveAdapter
        case unavailable
    }

    private let nodeManager: ZcashNodeManager
    private let liveAdapters: () -> [ZcashAdapter]
    private var cancellables = Set<AnyCancellable>()

    /// `liveAdapters` gives the adapters of the active Zcash wallets; it is read on each switch, never here.
    init(nodeManager: ZcashNodeManager, liveAdapters: @escaping () -> [ZcashAdapter]) {
        self.nodeManager = nodeManager
        self.liveAdapters = liveAdapters

        nodeManager.nodeUpdatedPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self] in
                self?.handleEndpointChange(blockchainType: $0)
            }
            .store(in: &cancellables)
    }

    /// Zcash changes the lightwalletd endpoint in place (synchronizer.restartSync), not by recreating the
    /// adapter over the same local DB (which would report synced from cache). switchTo validates the
    /// server and throws on failure; on failure we revert the stored selection to the endpoint actually
    /// applied so the UI stays in sync with reality.
    private func handleEndpointChange(blockchainType: BlockchainType) {
        guard blockchainType == .zcash else { return }

        let endpoint = ZcashAdapter.endpoint(url: nodeManager.node(blockchainType: .zcash).url)

        let adapters = liveAdapters()

        guard !adapters.isEmpty else { return }

        let requestedURL = nodeManager.node(blockchainType: .zcash).url

        Task { [weak self] in
            for adapter in adapters {
                do {
                    try await adapter.switchEndpoint(endpoint)
                } catch {
                    self?.revertSelection(to: adapter, failedURL: requestedURL)
                }
            }
        }
    }

    private func revertSelection(to adapter: ZcashAdapter, failedURL: URL) {
        // revert only while the failed target is still the persisted choice —
        // a newer user selection must not be clobbered by an older failure
        guard nodeManager.node(blockchainType: .zcash).url == failedURL,
              let appliedURL = adapter.currentEndpointURL,
              let node = nodeManager.allNodes(blockchainType: .zcash).first(where: { $0.url == appliedURL })
        else {
            return
        }

        nodeManager.setCurrent(node: node, blockchainType: .zcash)
    }

    func validateEndpoint(_ url: URL) async throws {
        let endpoint = ZcashAdapter.endpoint(url: url)
        let adapter = liveAdapters().first

        guard let adapter else {
            // no live wallet: nothing to switch — validate reachability with the standalone
            // probe instead; the selection is persisted and the next adapter starts on it
            guard await !SDKSynchronizer.pingEndpoints([endpoint]).isEmpty else {
                throw ValidationError.unavailable
            }
            return
        }

        // a live send no longer refuses the switch: ZcashOperationGuard queues it behind the broadcast
        guard await adapter.isEndpointAvailable(endpoint) else {
            throw ValidationError.unavailable
        }
    }
}
