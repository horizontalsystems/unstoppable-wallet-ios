import Foundation
import MarketKit
import MoneroKit
import WalletCore

@MainActor
class MoneroFeeSettingsViewModel: ObservableObject {
    private let service: MoneroTransactionService
    private let amount: MoneroSendAmount
    private let address: String
    private var feeTask: Task<Void, Never>?

    @Published var priorityCautionState: FieldCautionState = .none
    @Published var resetEnabled = false
    @Published var applyEnabled = false

    @Published var fee: Decimal?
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

        let service = service
        let amount = amount
        let address = address
        let priority = priority

        feeTask = Task { [weak self] in
            let fee = await Task.detached(priority: .userInitiated) {
                try? service.resolveFee(amount: amount, address: address, priority: priority)
            }.value

            guard !Task.isCancelled else {
                return
            }

            self?.fee = fee
        }
    }
}

extension MoneroFeeSettingsViewModel {
    func onReset() {
        priority = .default
        sync()
    }

    func apply() {
        service.set(priority: priority)
    }
}
