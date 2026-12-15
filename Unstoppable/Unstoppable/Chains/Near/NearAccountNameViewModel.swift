import Combine
import Foundation
import WalletCore
import WalletNear

/// A NEAR account the phrase controls, typed by hand when the search missed it (Android
/// `NearAccountNameViewModel`): it must exist and the phrase's key must have full access to it.
final class NearAccountNameViewModel: ObservableObject {
    private let service: NearAccountSearchService
    private let onEnterAccountId: (String) -> Void

    private var checkTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    @Published private(set) var state: State = .idle
    @Published var name: String = ""

    init(service: NearAccountSearchService, onEnterAccountId: @escaping (String) -> Void) {
        self.service = service
        self.onEnterAccountId = onEnterAccountId

        $name
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.checkTask?.cancel()
                self?.checkTask = nil
                self?.state = .idle
            }
            .store(in: &cancellables)
    }
}

extension NearAccountNameViewModel {
    var loading: Bool {
        state == .loading
    }

    /// a refused name stays refused until it is edited (editing resets the state to idle); a failed
    /// check can be tried again as is
    var buttonEnabled: Bool {
        switch state {
        case .idle, .checkFailed: return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .loading, .failed: return false
        }
    }

    var cautionState: CautionState {
        switch state {
        case let .failed(text): return .caution(Caution(text: text, type: .error))
        case .checkFailed: return .caution(Caution(text: "restore.near_account_name.check_failed".localized, type: .error))
        default: return .none
        }
    }

    func add() {
        let accountId = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        guard NearAccountSearchService.isValid(accountId: accountId) else {
            state = .failed(text: "restore.near_account_name.invalid".localized)
            return
        }

        state = .loading

        checkTask = Task { [weak self, service] in
            let check = await service.check(accountId: accountId)

            if Task.isCancelled {
                return
            }

            let result: State
            switch check {
            case .valid: result = .idle
            case .notFound: result = .failed(text: "restore.near_account_name.not_found".localized)
            case .noAccess: result = .failed(text: "restore.near_account_name.no_access".localized)
            case .checkFailed: result = .checkFailed
            }

            await self?.apply(result: result, accountId: accountId)
        }
    }

    /// Awaited from `checkTask`, so `Task.isCancelled` reads that task's cancellation.
    @MainActor
    private func apply(result: State, accountId: String) {
        // the name may have been edited while the result hopped here: its result must not land
        if Task.isCancelled {
            return
        }

        state = result
        if result == .idle {
            onEnterAccountId(accountId)
        }
    }
}

extension NearAccountNameViewModel {
    enum State: Equatable {
        case idle
        case loading
        case failed(text: String)
        case checkFailed
    }
}
