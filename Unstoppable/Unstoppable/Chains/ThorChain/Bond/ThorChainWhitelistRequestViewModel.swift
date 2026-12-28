import Combine
import Foundation
import MarketKit
import WalletCore
import WalletThorChain

/// Asks a node operator, through RUNEBond, to add this wallet's address as a bond provider. The request is a small RUNE
/// transfer to RUNEBond; the bond follows, as a separate transaction, once the operator has approved.
@MainActor
final class ThorChainWhitelistRequestViewModel: ObservableObject {
    private let service: ThorChainBondService
    private var cancellables = Set<AnyCancellable>()
    private var loadTask: Task<Void, Never>?
    private var loaded: Loaded?
    private var shownBefore = false
    private var reloadWhenLoaded = false

    let nodeAddress: String
    let input: ThorChainBondAmountInput

    @Published private(set) var loadState: ThorChainBondLoadState = .loading
    @Published private(set) var state = State()

    init(service: ThorChainBondService, nodeAddress: String) {
        self.service = service
        self.nodeAddress = nodeAddress
        input = ThorChainBondAmountInput(service: service)

        input.$amount
            .sink { [weak self] in self?.syncState(amount: $0) }
            .store(in: &cancellables)

        // whether the request's cost is covered follows the wallet's balance
        service.balancePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else {
                    return
                }

                syncState(amount: input.amount)
            }
            .store(in: &cancellables)

        // a request that was sent now stands in the way of another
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

        if loaded == nil {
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

    private nonisolated static func load(service: ThorChainBondService, nodeAddress: String, refresh: Bool, freshRequests: Bool) async throws -> Loaded? {
        guard let listing = try await service.runebond.listedNodes(refresh: refresh).first(where: { $0.nodeAddress == nodeAddress }),
              let node = try await service.node(address: nodeAddress)
        else {
            return nil
        }

        return try await Loaded(
            listing: listing,
            whitelisted: node.canBond,
            pending: service.hasPendingWhitelistRequest(nodeAddress: nodeAddress, refresh: freshRequests),
            config: service.runebond.config()
        )
    }

    private func handle(loaded: Loaded?) {
        loadTask = nil

        if let loaded {
            self.loaded = loaded
            syncState(amount: input.amount)
            loadState = .loaded
        } else if self.loaded == nil {
            // a failed re-read leaves the form as it was: the node and the requests are read again before the send
            loadState = .failed
        }

        if reloadWhenLoaded {
            reloadWhenLoaded = false
            load(refresh: false, freshRequests: true)
        }
    }

    private func syncState(amount: Decimal?) {
        let spendable = service.availableBalance

        guard let loaded else {
            state = State(availableBalance: spendable)
            return
        }

        let cost = loaded.config.minAmount + service.fee
        let error = WhitelistRequestRules.error(
            amount: amount, minBond: loaded.listing.minBond, spendable: spendable, cost: cost, whitelisted: loaded.whitelisted, pending: loaded.pending,
            decimals: token.decimals
        )

        state = State(
            availableBalance: spendable,
            maxBond: max(spendable - cost, 0),
            minBond: formatted(loaded.listing.minBond),
            requestCost: formatted(loaded.config.minAmount),
            error: error,
            exceedsBalance: error == nil && WhitelistRequestRules.exceedsBalance(amount: amount, spendable: spendable, cost: cost),
            amountEntered: (amount ?? 0) > 0
        )
    }

    private func formatted(_ amount: Decimal) -> String {
        ThorChainBondFormat.amount(amount, token: token)
    }

    private struct Loaded {
        let listing: RunebondNode
        let whitelisted: Bool
        let pending: Bool
        let config: RunebondConfig
    }
}

extension ThorChainWhitelistRequestViewModel {
    var token: Token {
        service.token
    }

    var nodeName: String {
        loaded?.listing.name ?? nodeAddress.shortened
    }

    var canProceed: Bool {
        loaded != nil && state.error == nil && state.amountEntered
    }

    /// What stands between the user and the next step, or "Next".
    var nextTitle: String {
        if state.error == .insufficientBalance {
            return "send.insufficient_balance".localized
        }

        if state.error == .belowMinimum {
            return "thorchain.bond.request.minimum".localized(state.minBond)
        }

        return state.amountEntered ? "send.next_button".localized : "send.enter_amount".localized
    }

    /// The minimum is told by the button; the others need a sentence.
    var errorText: String? {
        state.error?.text(decimals: token.decimals)
    }

    func onRetry() {
        load(refresh: true, freshRequests: true)
    }

    /// Back from the confirmation, or from another app: the node may list the wallet by now, or have a request waiting.
    func onShown() {
        // the form has only just opened: the load started with it is this one
        guard shownBefore else {
            shownBefore = true
            return
        }

        guard loadTask == nil else {
            reloadWhenLoaded = true
            return
        }

        load(refresh: false, freshRequests: true)
    }

    /// The node's minimum is the amount most requests are made for.
    func setMinimum() {
        if let loaded {
            input.set(amount: loaded.listing.minBond)
        }
    }

    func confirmation() -> ThorChainBondRoute.Confirmation? {
        guard canProceed, let loaded, let amount = input.amount else {
            return nil
        }

        return service.whitelistRequestSendData(nodeAddress: nodeAddress, intendedBond: amount, config: loaded.config).map {
            .init(sendData: $0, title: "thorchain.bond.request.confirm".localized, closesBonding: false)
        }
    }

    struct State {
        var availableBalance: Decimal = 0
        /// What could be bonded today: spendable RUNE less what the request takes.
        var maxBond: Decimal = 0
        var minBond = ""
        var requestCost = ""
        var error: WhitelistRequestError?
        /// The request is still allowed: the RUNE may arrive while the operator decides.
        var exceedsBalance = false
        var amountEntered = false
    }
}
