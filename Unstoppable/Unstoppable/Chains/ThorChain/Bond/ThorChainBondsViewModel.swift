import Combine
import Foundation
import RxSwift
import WalletCore
import WalletThorChain

@MainActor
final class ThorChainBondsViewModel: ObservableObject {
    private static let pendingRewardsInterval: Duration = .seconds(60)
    private static let runebondInterval: Duration = .seconds(180)

    private let balanceHiddenManager = Core.shared.balanceHiddenManager
    private let service: ThorChainBondService

    private var cancellables = Set<AnyCancellable>()
    private let disposeBag = DisposeBag()

    /// A watch account sees its bonds, but has no key to sign with.
    let canAct: Bool

    /// Read before `bonds`: the list is out before it is said to be known.
    private var bondsKnown: Bool
    private var bonds: [ThorChainBond]
    private var balanceHidden: Bool
    private var hiddenNodes: Set<String>

    // From RUNEBond; each stays as last loaded when a later load fails.
    private var nodeNames = [String: String]()
    private var whitelistRequests = [WhitelistRequest]()
    private var rewards: RunebondRewards?
    private var runebondUnavailable = false
    /// The first load has ended, well or not: what is missing after it is unavailable, not on its way.
    private var runebondLoaded = false

    /// What each node would pay this wallet if the churn came now, from THORChain itself. No yearly rate is shown from
    /// it: the reward pool is not empty after a churn, so the award over the time since the churn is not a rate.
    /// nil also while the wallet's nodes have never been read: "0" would then say there is nothing to come.
    private var pendingRewards: [String: Decimal]?
    private var pendingRewardsFailed = false
    /// The nodes `pendingRewards` is about, those that hold a bond; nil while not known.
    private var bondedNodes: Set<String>?

    /// Both run only while the page is in front, see `onShown()`.
    private var pendingRewardsTask: Task<Void, Never>?
    private var runebondTask: Task<Void, Never>?

    @Published private(set) var state = State()

    init(service: ThorChainBondService) {
        self.service = service
        canAct = service.canSign
        bondsKnown = service.bondsKnown
        bonds = service.bonds
        balanceHidden = balanceHiddenManager.balanceHidden
        hiddenNodes = service.hiddenNodes

        service.bondsPublisher
            .map { _ in () }
            .merge(with: service.bondsKnownPublisher.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncBonds() }
            .store(in: &cancellables)

        balanceHiddenManager.balanceHiddenObservable
            .observeOn(MainScheduler.instance)
            .subscribe(onNext: { [weak self] in
                self?.balanceHidden = $0
                self?.syncState()
            })
            .disposed(by: disposeBag)

        syncBonds()

        // the node's status decides whether a bond can be returned; show the current one
        service.refresh()
    }

    deinit {
        pendingRewardsTask?.cancel()
        runebondTask?.cancel()
    }

    private func syncBonds() {
        bondsKnown = service.bondsKnown
        bonds = service.bonds
        syncBondedNodes()
        set(hiddenNodes: ThorChainHiddenNodes.withoutBonded(hidden: hiddenNodes, bonds: bonds))
        syncState()
    }

    private func syncBondedNodes() {
        let bondedNodes = bondsKnown ? Set(bonds.filter { $0.amount > 0 }.map(\.nodeAddress)) : nil

        guard bondedNodes != self.bondedNodes else {
            return
        }

        self.bondedNodes = bondedNodes
        // the sum of the nodes there were before is not that of these
        pendingRewards = nil
        pendingRewardsFailed = false

        if pendingRewardsTask != nil {
            repeatPendingRewards()
        }
    }

    private func set(hiddenNodes: Set<String>) {
        guard hiddenNodes != self.hiddenNodes else {
            return
        }

        self.hiddenNodes = hiddenNodes
        service.hiddenNodes = hiddenNodes
    }

    private func syncState() {
        let requests = RunebondRequests.shown(requests: whitelistRequests, now: Date())
        let approved = Set(requests.filter { $0.status == .approved }.map(\.nodeAddress))

        let state = State(
            total: formatted(ThorChainBondAmounts.total(bonds: bonds, known: bondsKnown), loading: !bondsKnown),
            earned: formatted(rewards?.total, loading: !runebondLoaded),
            nextReward: formatted(pendingRewards.map { $0.values.reduce(0, +) }, loading: !pendingRewardsFailed),
            bonds: bonds
                // a node that approved a request holds no bond yet; the request row stands for it
                .filter { !($0.amount == 0 && approved.contains($0.nodeAddress)) }
                .filter { !ThorChainHiddenNodes.isHidden($0, hidden: hiddenNodes) }
                .map { bond in
                    BondViewItem(
                        nodeAddress: bond.nodeAddress,
                        title: title(nodeAddress: bond.nodeAddress),
                        status: bond.status.title,
                        amount: formatted(bond.amount),
                        earned: rewards?.byNode[bond.nodeAddress].flatMap { $0 > 0 ? formatted($0) : nil },
                        nextReward: pendingRewards?[bond.nodeAddress].flatMap { $0 > 0 ? formatted($0) : nil },
                        hasBond: bond.amount > 0
                    )
                },
            bondsKnown: bondsKnown,
            hiddenCount: bonds.filter { ThorChainHiddenNodes.isHidden($0, hidden: hiddenNodes) }.count,
            requests: requests.map { request in
                RequestViewItem(
                    nodeAddress: request.nodeAddress,
                    title: title(nodeAddress: request.nodeAddress),
                    subtitle: subtitle(request: request),
                    amount: formatted(request.intendedBond),
                    intendedBond: request.intendedBond,
                    approved: request.status == .approved
                )
            },
            // a watch account has none to ask for
            requestsLoading: canAct && !runebondLoaded,
            runebondUnavailable: runebondUnavailable
        )

        if state != self.state {
            self.state = state
        }
    }

    private func title(nodeAddress: String) -> String {
        nodeNames[nodeAddress] ?? nodeAddress.shortened
    }

    /// nil while the amount is on its way.
    private func formatted(_ amount: Decimal?, loading: Bool) -> String? {
        amount == nil && loading ? nil : formatted(amount)
    }

    private func formatted(_ amount: Decimal?) -> String {
        let style: WalletInfoView.ValueFormatStyle

        if let amount {
            style = balanceHidden ? .hiddenAmount : .fullAmount(AppValue(token: service.token, value: amount))
        } else {
            style = .unknown
        }

        return style.formatted
    }

    /// What the user is waiting for, or can do, about a request.
    private func subtitle(request: WhitelistRequest) -> String {
        switch request.status {
        case .approved: return "thorchain.bond.request.approved".localized
        case .rejected: return "thorchain.bond.request.rejected".localized
        case .pending, .bonded, .unknown:
            // a request lasts days, never a year: the year would only make the line wrap
            return request.expiresAt.map { "thorchain.bond.request.pending_until".localized(DateHelper.instance.formatShortDateOnly(date: $0)) }
                ?? "thorchain.bond.request.pending".localized
        }
    }

    private func loadPendingRewards() async {
        guard let bondedNodes else {
            return
        }

        var loaded = [String: Decimal]()

        do {
            for nodeAddress in bondedNodes {
                // an address that is no longer a node owes nothing: zero is its reward, not a stand-in for "unknown"
                loaded[nodeAddress] = try await service.node(address: nodeAddress)?.pendingReward ?? 0
            }
        } catch {
            // the page left the screen, or the nodes are others now: a call cut short is not a failure to show
            if !Task.isCancelled, pendingRewards == nil {
                pendingRewardsFailed = true
                syncState()
            }

            return
        }

        guard !Task.isCancelled else {
            return
        }

        pendingRewards = loaded
        syncState()
    }

    private func loadRunebond(refresh: Bool) async {
        // a call that has started tells RUNEBond the wallet's address, also when the page is gone by then
        guard !Task.isCancelled else {
            return
        }

        // together, so that a slow answer to one does not hold back the others
        async let listing = Self.result { [service] in try await service.runebond.listedNodes() }
        async let requestsAnswer = whitelistRequestsAnswer(refresh: refresh)
        async let rewardsAnswer = Self.result { [service] in try await service.rewards(refresh: refresh) }

        // names only: a failure here leaves short addresses
        let nodes = try? await listing.get()
        let requests = await requestsAnswer
        let rewards = await rewardsAnswer

        // the page left the screen: a call cut short is not a failure to show
        guard !Task.isCancelled else {
            return
        }

        if let nodes {
            nodeNames = nodes.reduce(into: [:]) { $0[$1.nodeAddress] = $1.name }
        }

        var failed = false

        switch requests {
        case let .success(requests): whitelistRequests = requests
        case .failure: failed = true
        case nil: ()
        }

        switch rewards {
        case let .success(rewards): self.rewards = rewards
        case .failure: failed = true
        }

        runebondUnavailable = failed
        runebondLoaded = true
        syncState()
    }

    /// nil for a watch account, which has none to ask for.
    private func whitelistRequestsAnswer(refresh: Bool) async -> Result<[WhitelistRequest], Error>? {
        guard canAct else {
            return nil
        }

        return await Self.result { [service] in try await service.whitelistRequests(refresh: refresh) }
    }

    private static func result<Value>(_ body: () async throws -> Value) async -> Result<Value, Error> {
        do {
            return try await .success(body())
        } catch {
            return .failure(error)
        }
    }

    // The loops hold the view model only while it loads, not while they wait, so that it can go away and cancel them.

    private func repeatPendingRewards() {
        pendingRewardsTask?.cancel()
        pendingRewardsTask = Task { [weak self] in
            while !Task.isCancelled {
                guard await self?.loadPendingRewards() != nil else {
                    return
                }

                try? await Task.sleep(for: Self.pendingRewardsInterval)
            }
        }
    }

    private func repeatRunebond() {
        runebondTask?.cancel()
        runebondTask = Task { [weak self] in
            // the first read may be a minute old: coming back from sending a request should not ask again for what is known
            var refresh = false

            while !Task.isCancelled {
                guard await self?.loadRunebond(refresh: refresh) != nil else {
                    return
                }

                refresh = true
                try? await Task.sleep(for: Self.runebondInterval)
            }
        }
    }
}

extension ThorChainBondsViewModel {
    /// Reads RUNEBond and the pending rewards now, and again at intervals, until `onHidden()`. Asking RUNEBond tells it
    /// the wallet's address, so that is done only while the user is looking at the result.
    func onShown() {
        guard runebondTask == nil else {
            return
        }

        repeatPendingRewards()
        repeatRunebond()
    }

    func onHidden() {
        pendingRewardsTask?.cancel()
        pendingRewardsTask = nil
        runebondTask?.cancel()
        runebondTask = nil
    }

    /// Takes a node that holds none of the wallet's RUNE off the page.
    func hide(nodeAddress: String) {
        guard bonds.contains(where: { $0.nodeAddress == nodeAddress && ThorChainHiddenNodes.canHide($0) }) else {
            return
        }

        set(hiddenNodes: hiddenNodes.union([nodeAddress]))
        syncState()
    }

    func showHidden() {
        set(hiddenNodes: [])
        syncState()
    }

    struct State: Equatable {
        /// These three are nil while they load.
        var total: String?
        var earned: String?
        var nextReward: String?
        var bonds = [BondViewItem]()
        /// False while the wallet's nodes have never been read: "no bonds" is then not known.
        var bondsKnown = false
        var hiddenCount = 0
        var requests = [RequestViewItem]()
        var requestsLoading = false
        /// RUNEBond did not answer, or the history could not be read: requests and earnings on the page may be missing or old.
        var runebondUnavailable = false
    }

    struct BondViewItem: Hashable {
        let nodeAddress: String
        let title: String
        let status: String
        let amount: String
        let earned: String?
        let nextReward: String?
        /// False for a node that lists the wallet but holds none of its RUNE yet.
        let hasBond: Bool
    }

    struct RequestViewItem: Hashable {
        let nodeAddress: String
        let title: String
        let subtitle: String
        let amount: String
        let intendedBond: Decimal
        let approved: Bool
    }
}
