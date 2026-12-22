import Foundation
import MoneroKit
import WalletCore

/// The priority of a Monero send, in the kit's order: the host's picker selects by position in `allCases`.
public enum MoneroPriority: CaseIterable, Hashable, Sendable {
    case `default`, low, medium, high

    init(_ priority: MoneroKit.SendPriority) {
        switch priority {
        case .default: self = .default
        case .low: self = .low
        case .medium: self = .medium
        case .high: self = .high
        }
    }

    var kit: MoneroKit.SendPriority {
        switch self {
        case .default: return .default
        case .low: return .low
        case .medium: return .medium
        case .high: return .high
        }
    }

    /// The name of the priority, in the package's words.
    public var title: String {
        kit.description
    }
}

/// The priority of a Monero send and the fee each priority costs, for the host's fee settings screen. `priority` and
/// `apply(priority:)` are for the main thread; `fee(priority:)` may be called from any task. Not `Sendable`.
public final class MoneroFeeSettingsService {
    private let transactionService: MoneroTransactionService
    private let amount: MoneroSendAmount
    private let address: String

    init(transactionService: MoneroTransactionService, amount: MoneroSendAmount, address: String) {
        self.transactionService = transactionService
        self.amount = amount
        self.address = address
    }
}

public extension MoneroFeeSettingsService {
    /// The priority the send uses now.
    var priority: MoneroPriority {
        MoneroPriority(transactionService.priority)
    }

    /// The fee of the send at `priority`, in XMR; nil when the estimate fails. It waits on the wallet queue, which a
    /// sync or a send can hold for seconds, off the caller's thread, and keeps running when the calling task is
    /// cancelled.
    func fee(priority: MoneroPriority) async -> Decimal? {
        let transactionService = transactionService
        let amount = amount
        let address = address
        let kitPriority = priority.kit

        return await Task.detached(priority: .userInitiated) {
            try? transactionService.resolveFee(amount: amount, address: address, priority: kitPriority)
        }.value
    }

    /// Makes the send use `priority`; the send screen refreshes through the transaction service.
    func apply(priority: MoneroPriority) {
        transactionService.set(priority: priority.kit)
    }
}

public extension MoneroPlugin {
    /// nil unless `transactionService` is Monero's and `feeData` is the fee data of a Monero send.
    func feeSettingsService(transactionService: ITransactionService, feeData: FeeData) -> MoneroFeeSettingsService? {
        guard let transactionService = transactionService as? MoneroTransactionService, let payload = feeData.moneroPayload else {
            return nil
        }

        return MoneroFeeSettingsService(transactionService: transactionService, amount: payload.amount, address: payload.address)
    }
}
