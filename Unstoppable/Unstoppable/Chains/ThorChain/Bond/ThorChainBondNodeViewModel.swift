import Combine
import Foundation
import WalletCore
import WalletThorChain

/// One RUNEBond node: the operator's terms, the node's state on THORChain, and what this wallet can do with it now.
@MainActor
final class ThorChainBondNodeViewModel: ObservableObject {
    private let service: ThorChainBondService
    private var cancellables = Set<AnyCancellable>()

    private var loadTask: Task<Void, Never>?
    private var shownBefore = false
    private var reloadWhenLoaded = false

    let nodeAddress: String

    @Published private(set) var loadState: ThorChainBondLoadState = .loading
    @Published private(set) var viewItem: ViewItem?

    init(service: ThorChainBondService, nodeAddress: String) {
        self.service = service
        self.nodeAddress = nodeAddress

        service.runebond.requestsChangedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.load(refresh: false, freshRequests: false) }
            .store(in: &cancellables)

        load(refresh: false, freshRequests: false)
    }

    deinit {
        loadTask?.cancel()
    }

    private func load(refresh: Bool, freshRequests: Bool) {
        loadTask?.cancel()

        if viewItem == nil {
            loadState = .loading
        }

        loadTask = Task { [weak self, service, nodeAddress] in
            let loaded = try? await Self.load(service: service, nodeAddress: nodeAddress, refresh: refresh, freshRequests: freshRequests)

            guard !Task.isCancelled else {
                return
            }

            self?.handle(loaded: loaded)
        }
    }

    /// `freshRequests`: the request's status is asked for again instead of taken from the answer kept for a minute; the
    /// list of nodes, which changes rarely, is not. nil when the node is not listed any more, or is no longer a node.
    private nonisolated static func load(service: ThorChainBondService, nodeAddress: String, refresh: Bool, freshRequests: Bool) async throws -> Loaded? {
        // Both must be known before a request can be offered: sending one to a node that already lists the wallet, or that
        // has one waiting, costs RUNE for nothing.
        guard let listing = try await service.runebond.listedNodes(refresh: refresh).first(where: { $0.nodeAddress == nodeAddress }),
              let node = try await service.node(address: nodeAddress)
        else {
            return nil
        }

        let request = service.canSign
            ? try await WhitelistRequestRules.latest(requests: service.whitelistRequests(refresh: freshRequests), nodeAddress: nodeAddress)
            : nil
        // by the rule of the request form, which takes more than the status into account; the answer is the one just read
        let pending = service.canSign ? try await service.hasPendingWhitelistRequest(nodeAddress: nodeAddress, refresh: false) : false

        return Loaded(listing: listing, node: node, request: request, pending: pending)
    }

    private func handle(loaded: Loaded?) {
        loadTask = nil

        if let loaded {
            viewItem = viewItem(loaded: loaded)
            loadState = .loaded
        } else if viewItem == nil {
            // a failed re-read leaves the page as it was: the request form reads the node again itself
            loadState = .failed
        }

        if reloadWhenLoaded {
            reloadWhenLoaded = false
            load(refresh: false, freshRequests: true)
        }
    }

    private func viewItem(loaded: Loaded) -> ViewItem {
        ViewItem(
            name: loaded.listing.name,
            description: loaded.listing.description,
            logoUrl: loaded.listing.logoUrl,
            profileUrl: loaded.listing.profileUrl,
            status: loaded.node.status.title,
            // what the chain takes, not what the listing advertises: the two need not agree
            operatorFee: ThorChainBondFormat.percent(loaded.node.operatorFeePercent),
            minBond: formatted(loaded.listing.minBond),
            totalBond: formatted(loaded.node.totalBond),
            targetTotalBond: loaded.listing.targetTotalBond.map { formatted($0) },
            action: action(loaded: loaded)
        )
    }

    /// The node decides whether the wallet may bond; a request matters only until it does.
    private func action(loaded: Loaded) -> Action? {
        guard service.canSign else {
            return nil
        }

        if loaded.node.canBond {
            return .bond(amount: loaded.request.flatMap { $0.status == .approved ? $0.intendedBond : nil })
        }

        return loaded.pending ? .requestPending : .requestWhitelist
    }

    private func formatted(_ amount: Decimal) -> String {
        ThorChainBondFormat.amount(amount, token: service.token)
    }

    private struct Loaded {
        let listing: RunebondNode
        let node: ThorChainNode
        let request: WhitelistRequest?
        let pending: Bool
    }
}

extension ThorChainBondNodeViewModel {
    func onRetry() {
        load(refresh: true, freshRequests: true)
    }

    /// The page is in front again. The operator decides in their own time, often while the app is away: the node is read
    /// again, so an approval turns "Request Pending" into "Bond" without the page having to be reopened.
    func onShown() {
        // the page has only just opened: the load started with it is this one
        guard shownBefore else {
            shownBefore = true
            return
        }

        // a load under way may have read the node before the app went away: the node is read once more after it
        guard loadTask == nil else {
            reloadWhenLoaded = true
            return
        }

        load(refresh: false, freshRequests: true)
    }

    enum Action {
        /// `amount`: the bond an approved request was made for.
        case bond(amount: Decimal?)
        case requestPending
        case requestWhitelist
    }

    struct ViewItem {
        /// nil for a node its operator did not name; it then goes by its address.
        let name: String?
        let description: String?
        let logoUrl: String?
        let profileUrl: String?
        let status: String
        let operatorFee: String
        let minBond: String
        let totalBond: String
        let targetTotalBond: String?
        /// nil for a watch account.
        let action: Action?
    }
}
