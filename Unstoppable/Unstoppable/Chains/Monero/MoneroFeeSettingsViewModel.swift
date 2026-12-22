import Combine
import Foundation
import WalletCore
import WalletMonero

@MainActor
final class MoneroFeeSettingsViewModel: ObservableObject {
    private let service: MoneroFeeSettingsService
    private var feeTask: Task<Void, Never>?

    @Published private(set) var resetEnabled = false
    @Published private(set) var applyEnabled = false

    @Published private(set) var fee: Decimal?
    /// True while the fee of the selected priority is being estimated.
    @Published private(set) var feeLoading = false
    @Published var priority: MoneroPriority {
        didSet {
            sync()
        }
    }

    init(service: MoneroFeeSettingsService) {
        self.service = service

        priority = service.priority

        sync()
    }

    deinit {
        feeTask?.cancel()
    }

    /// The estimate waits on the wallet queue, which a sync or a send can hold for seconds: it runs off the main
    /// thread, and a change of priority cancels the estimate of the previous one.
    private func sync() {
        applyEnabled = service.priority != priority
        resetEnabled = priority != .default

        feeTask?.cancel()

        // The fee of the previous priority is not shown as the fee of this one.
        fee = nil
        feeLoading = true

        feeTask = Task { [weak self, service, priority] in
            // A priority changed again before this task ran: its estimate would be discarded.
            guard !Task.isCancelled else {
                return
            }

            let fee = await service.fee(priority: priority)
            self?.apply(fee: fee)
        }
    }

    private func apply(fee: Decimal?) {
        guard !Task.isCancelled else {
            return
        }

        self.fee = fee
        feeLoading = false
    }
}

extension MoneroFeeSettingsViewModel {
    func onReset() {
        // The didSet of `priority` syncs.
        priority = .default
    }

    func apply() {
        service.apply(priority: priority)
    }
}
