import Foundation
import MarketKit
import MoneroKit
import WalletCore

@MainActor
final class MoneroFeeSettingsViewModel: ObservableObject {
    private let service: MoneroTransactionService
    private let amount: MoneroSendAmount
    private let address: String
    private var feeTask: Task<Void, Never>?

    @Published var priorityCautionState: FieldCautionState = .none
    @Published var resetEnabled = false
    @Published var applyEnabled = false

    @Published var fee: Decimal?
    /// True while the fee of the selected priority is being estimated.
    @Published var feeLoading = false
    @Published var priority: MoneroKit.SendPriority {
        didSet {
            sync()
        }
    }

    init(service: MoneroTransactionService, amount: MoneroSendAmount, address: String) {
        self.service = service
        self.amount = amount
        self.address = address

        priority = service.priority

        sync()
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

        let service = service
        let amount = amount
        let address = address
        let priority = priority

        feeTask = Task { [weak self] in
            // A priority changed again before this task ran: its estimate would be discarded.
            guard !Task.isCancelled else {
                return
            }

            let fee = await Task.detached(priority: .userInitiated) {
                try? service.resolveFee(amount: amount, address: address, priority: priority)
            }.value

            guard !Task.isCancelled else {
                return
            }

            self?.fee = fee
            self?.feeLoading = false
        }
    }
}

extension MoneroFeeSettingsViewModel {
    func onReset() {
        // The didSet of `priority` syncs.
        priority = .default
    }

    func apply() {
        service.set(priority: priority)
    }
}
