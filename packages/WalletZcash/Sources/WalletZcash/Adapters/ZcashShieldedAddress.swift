import Combine
import Foundation
import WalletCore

/// One address per consumer. The menu keeps its result for the adapter lifetime,
/// while each new Shielded screen requests a fresh address.
final class ZcashShieldedAddress: ObservableObject {
    enum Readiness {
        case waiting, prepared, syncing, synced, failed
    }

    @Published private(set) var state: DataStatus<String> = .loading
    private var subscription: AnyCancellable?
    private var task: Task<Void, Never>?
    private var readinessRevision = 0

    deinit {
        task?.cancel()
    }

    func bind(to source: CurrentValueSubject<Readiness, Never>, generate: @escaping () async throws -> String) {
        subscription = source.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] readiness in
                guard let self, state.data == nil else { return }
                readinessRevision += 1
                switch readiness {
                case .waiting, .failed:
                    task?.cancel()
                    task = nil
                    state = readiness == .waiting ? .loading : .failed(ZcashWalletError.noReceiveAddress)
                case .prepared, .syncing, .synced:
                    request(generate)
                }
            }
    }

    private func request(_ generate: @escaping () async throws -> String) {
        guard task == nil else { return }
        state = .loading
        let startedAt = readinessRevision
        task = Task { @MainActor [weak self] in
            do {
                let address = try await generate()
                guard !Task.isCancelled, let self else { return }
                task = nil
                state = .completed(address)
            } catch {
                guard !Task.isCancelled, let self else { return }
                task = nil
                // The first request can precede the wallet DB's chain tip. Retry only
                // on a new readiness event, including one received during the await.
                if startedAt != readinessRevision {
                    request(generate)
                } else {
                    state = .failed(error)
                }
            }
        }
    }
}
