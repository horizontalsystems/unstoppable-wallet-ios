import Combine
import Foundation
import WalletCore
import WalletNear

/// Which of the NEAR accounts a restored phrase controls the wallet opens (Android `NearAccountPickerViewModel`).
final class NearAccountPickerViewModel: ObservableObject {
    private static let balanceDecimals = 8

    let service: NearAccountSearchService
    private let onSelect: (String) -> Void
    private let onUseDefault: () -> Void

    @Published var state: State = .loading
    @Published var selectedAccountId: String?

    private var accounts: [NearAccountCandidate] = []

    private let finishSubject = PassthroughSubject<Void, Never>()
    var finishPublisher: AnyPublisher<Void, Never> {
        finishSubject.eraseToAnyPublisher()
    }

    init(service: NearAccountSearchService, onSelect: @escaping (String) -> Void, onUseDefault: @escaping () -> Void) {
        self.service = service
        self.onSelect = onSelect
        self.onUseDefault = onUseDefault
    }

    private func rows() -> [Row] {
        NearAccountOrdering.ordered(accounts).map { account in
            let isImplicit = account.accountId == service.implicitAccountId
            var subtitleParts = [String]()

            if let availableNear = account.availableNear {
                subtitleParts.append(ValueFormatter.instance.formatFull(value: availableNear, decimalCount: Self.balanceDecimals, symbol: "NEAR") ?? "")
            }
            if isImplicit {
                subtitleParts.append("restore.near_account.default_account".localized)
            }

            return Row(
                accountId: account.accountId,
                title: isImplicit ? NearAccountOrdering.shortened(account.accountId) : account.accountId,
                subtitle: subtitleParts.joined(separator: " · "),
                warnings: NearAccountOrdering.warnings(account)
            )
        }
    }
}

extension NearAccountPickerViewModel {
    /// Searches the phrase's accounts and loads their details; the list is shown once all are in.
    @MainActor
    func load() async {
        state = .loading

        do {
            // the implicit account comes first and is always listed, even unfunded: the page never
            // closes on its own (Android does, which on iOS flashes the sheet)
            let found = try await service.find()

            let entered = accounts.filter { account in !found.contains { $0.accountId == account.accountId } }

            // keep the search's order: implicit first, then the index's order
            accounts = found + entered
            if selectedAccountId == nil {
                selectedAccountId = NearAccountOrdering.preselected(accounts)
            }
            state = .loaded(rows: rows())
        } catch is CancellationError {
            // no-op
        } catch {
            if Task.isCancelled {
                return
            }
            state = .failed
        }
    }

    /// An account the user typed and the chain confirmed: listed, if not already, and selected.
    @MainActor
    func add(accountId: String) async {
        if !accounts.contains(where: { $0.accountId == accountId }) {
            await accounts.append(service.candidate(accountId: accountId))
        }

        selectedAccountId = accountId
        state = .loaded(rows: rows())
    }

    func select() {
        guard let selectedAccountId else {
            return
        }

        onSelect(selectedAccountId)
        finishSubject.send()
    }

    /// The implicit account, unless the phrase's key is known to be gone from it. A check that fails
    /// lets it through: a failed search is usually the connection, and the implicit account is the phrase's own.
    @MainActor
    func useDefault() async {
        if await service.defaultAccountAccessLost() {
            HudHelper.instance.show(banner: .error(string: "restore.near_account.access_lost".localized))
            return
        }

        onUseDefault()
        finishSubject.send()
    }
}

extension NearAccountPickerViewModel {
    enum State {
        case loading
        case loaded(rows: [Row])
        case failed
    }

    struct Row: Identifiable, Equatable {
        let accountId: String
        let title: String
        let subtitle: String
        let warnings: [NearAccountOrdering.Warning]

        var id: String {
            accountId
        }
    }
}
