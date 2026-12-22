import Combine
import Foundation
import MarketKit
import MoneroKit
import WalletCore

class MoneroTransactionService: TransactionService {
    override class func instance(sendData _: SendData, baseToken: Token, initialTransactionSettings _: InitialTransactionSettings?) -> ITransactionService? {
        guard baseToken.blockchainType == .monero,
              let adapter = MoneroPlugin.shared.adapterManager.adapter(for: baseToken) as? MoneroAdapter
        else { return nil }
        return MoneroTransactionService(adapter: adapter)
    }

    private let adapter: MoneroAdapter

    private(set) var priority: MoneroKit.SendPriority = .default
    private let updateSubject = PassthroughSubject<Void, Never>()

    init(adapter: MoneroAdapter) {
        self.adapter = adapter
    }
}

extension MoneroTransactionService {
    func resolveFee(amount: MoneroSendAmount, address: String, priority: MoneroKit.SendPriority) throws -> Decimal {
        try adapter.current(adapterManager: MoneroPlugin.shared.adapterManager).estimateFee(amount: amount, address: address, priority: priority)
    }

    func set(priority: MoneroKit.SendPriority) {
        self.priority = priority
        updateSubject.send()
    }
}

extension MoneroTransactionService: ITransactionService {
    var transactionSettings: TransactionSettings? {
        .monero(priority: priority)
    }

    var modified: Bool {
        priority != .default
    }

    var cautions: [CautionNew] {
        []
    }

    var updatePublisher: AnyPublisher<Void, Never> {
        updateSubject.eraseToAnyPublisher()
    }

    func sync() async throws {}
}
