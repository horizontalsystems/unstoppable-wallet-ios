import Combine
import Foundation
import WalletCore

/// The input and rules of a bond or an unbond form.
@MainActor
public final class ThorChainBondFormService {
    private let service: ThorChainBondService
    private let action: ThorChainBondAction

    private var nodeAddress: String?
    private var node: ThorChainNode?
    /// `loading` while `node` is set: the node shown is outdated, a re-read is owed
    private var nodeState: ThorChainBondRules.NodeState = .none
    private var amount: Decimal?
    /// the bond shown when `amount` covered all of it, until the amount is set again
    private var shownBond: Decimal?
    /// an earlier bond or unbond of the account to the node is still without an outcome
    private var unsettled = false

    private var nodeTask: Task<Void, Never>?
    private var unsettledTask: Task<Void, Never>?
    /// The account's history changed while the node was being read: what was read of the node may be older.
    private var historyChanged = false
    private var cancellables = Set<AnyCancellable>()

    @Published public private(set) var state = State()

    public init(service: ThorChainBondService, action: ThorChainBondAction, nodeAddress: String?) {
        self.service = service
        self.action = action
        self.nodeAddress = nodeAddress

        // RUNE arriving while the form is open lifts a balance error without the amount being typed again
        service.balancePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncState() }
            .store(in: &cancellables)

        // an earlier transaction to the node that has got its outcome no longer stands in the way
        service.transactionsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncUnsettled() }
            .store(in: &cancellables)

        loadNode()
    }

    deinit {
        nodeTask?.cancel()
        unsettledTask?.cancel()
    }

    /// What becomes of the node shown while it is read again.
    private enum LoadMode {
        case replace
        /// It stays until the answer, and after a failure, unless a transaction got its outcome meanwhile.
        case keep
        /// It stays until the answer, but the bond may have moved since it was read. The form does not proceed until a read
        /// succeeds, as the whole of an old bond is not the whole of the present one; `nodeState` stays `loading` for that
        /// also when this read is replaced.
        case keepOutdated
    }

    /// `followUp`: the read is owed to a change during the one before it.
    private func loadNode(_ mode: LoadMode = .replace, followUp: Bool = false) {
        nodeTask?.cancel()
        nodeTask = nil
        unsettledTask?.cancel()
        historyChanged = false

        if mode == .replace {
            node = nil
            unsettled = false
        }

        guard let nodeAddress else {
            nodeState = .none
            syncState()
            return
        }

        if mode != .keep {
            nodeState = .loading
            syncState()
        }

        nodeTask = Task { [weak self, service] in
            let unsettledBefore = await service.mayHaveUnsettledBond(nodeAddress: nodeAddress)
            let result: Result<ThorChainNode?, Error>

            do {
                result = try await .success(service.node(address: nodeAddress))
            } catch {
                result = .failure(error)
            }

            // after the node, which can take many seconds: a bond sent meanwhile must count
            let unsettled = await service.mayHaveUnsettledBond(nodeAddress: nodeAddress)

            guard !Task.isCancelled else {
                return
            }

            self?.handle(result: result, unsettledBefore: unsettledBefore, unsettled: unsettled, followUp: followUp)
        }
    }

    private func handle(result: Result<ThorChainNode?, Error>, unsettledBefore: Bool, unsettled: Bool, followUp: Bool) {
        nodeTask = nil

        switch result {
        case let .success(node):
            self.unsettled = unsettled
            self.node = node

            // the read may have seen the node before or after the change
            let changedMeanwhile = ThorChainBondRules.needsAnotherRead(
                unsettledBefore: unsettledBefore, unsettled: unsettled, historyChanged: historyChanged, followUp: followUp
            )

            if node != nil, changedMeanwhile {
                loadNode(.keepOutdated, followUp: true)
                return
            }

            nodeState = node == nil ? .notANode : .loaded
        case .failure:
            // the node shown before stays, unless it is outdated: marked so, or from before an outcome. A change of the
            // history alone says nothing of the node
            if node == nil || nodeState == .loading || ((self.unsettled || unsettledBefore) && !unsettled) {
                node = nil
                nodeState = .failed
            }

            self.unsettled = unsettled
        }

        syncState()
    }

    private func syncUnsettled() {
        guard nodeTask == nil else {
            historyChanged = true
            return
        }

        guard let nodeAddress, nodeState == .loaded else {
            return
        }

        unsettledTask?.cancel()
        unsettledTask = Task { [weak self, service] in
            let unsettled = await service.mayHaveUnsettledBond(nodeAddress: nodeAddress)

            guard !Task.isCancelled, let self else {
                return
            }

            let settled = self.unsettled && !unsettled
            self.unsettled = unsettled

            if settled {
                // the bond on the node is another one now
                loadNode(.keepOutdated)
            } else {
                syncState()
            }
        }
    }

    private func syncState() {
        let storedBond = service.bonds.first { $0.nodeAddress == nodeAddress }?.amount
        let spendable = service.availableBalance
        let fee = service.fee
        let available = ThorChainBondRules.available(action: action, spendable: spendable, fee: fee, node: node, storedBond: storedBond)
        shownBond = ThorChainBondRules.shownBond(earlier: shownBond, action: action, amount: amount, available: available)

        let error = ThorChainBondRules.error(
            action: action, nodeState: nodeState, node: node, unsettled: unsettled, amount: amount, spendable: spendable, fee: fee, storedBond: storedBond,
            shownBond: shownBond, decimals: service.token.decimals
        )

        state = State(
            nodeAddress: nodeAddress,
            node: node,
            nodeLoading: nodeState == .loading,
            availableBalance: available,
            amount: amount,
            error: error,
            canProceed: nodeState == .loaded && error == nil && (amount ?? 0) > 0
        )
    }
}

public extension ThorChainBondFormService {
    /// `nodeAddress` in its canonical form, see `ThorChainBondService.validNodeAddress`. The same address is read again
    /// only after a failure.
    func set(nodeAddress: String) {
        guard nodeAddress != self.nodeAddress || nodeState == .failed else {
            return
        }

        if nodeAddress != self.nodeAddress {
            shownBond = nil
        }

        self.nodeAddress = nodeAddress
        loadNode()
    }

    /// Reads the node again: its status, or whether it lists the account, can have changed since. So can the bond, which an
    /// unbond is measured against: that form waits for the answer.
    func reload() {
        guard node != nil else {
            loadNode()
            return
        }

        loadNode(action == .unbond ? .keepOutdated : .keep)
    }

    /// Also with the same amount: the user has then chosen it again, for the bond shown now.
    func set(amount: Decimal?) {
        self.amount = amount
        shownBond = nil
        syncState()
    }

    /// nil unless the form can proceed.
    func sendData() -> SendData? {
        guard state.canProceed, let nodeAddress = state.nodeAddress, let amount = state.amount else {
            return nil
        }

        let kind: ThorChainBondSendPayload.Kind

        switch action {
        case .bond:
            kind = .bond(nodeAddress: nodeAddress, amount: amount)
        case .unbond:
            kind = .unbond(nodeAddress: nodeAddress, amount: amount, shownBond: shownBond)
        }

        return .chain(ThorChainBondSendPayload(token: service.token, kind: kind))
    }

    struct State {
        public var nodeAddress: String?
        public var node: ThorChainNode?
        public var nodeLoading = false
        /// What the amount is taken from; nil while the bond on the node is not known.
        public var availableBalance: Decimal?
        public var amount: Decimal?
        public var error: ThorChainBondError?
        public var canProceed = false
    }
}
