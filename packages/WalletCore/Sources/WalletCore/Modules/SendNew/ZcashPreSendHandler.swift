#if canImport(ZODLSwiftWalletSDK) // iOS-only library: no Mac Catalyst build
import Combine
import Foundation
import MarketKit
import RxSwift

class ZcashPreSendHandler: PreSendHandler {
    override class func instance(wallet: Wallet, address _: ResolvedAddress?) -> IPreSendHandler? {
        guard let adapter = Core.shared.adapterManager.adapter(for: wallet) as? ZcashAdapter else { return nil }
        return ZcashPreSendHandler(token: wallet.token, adapter: adapter)
    }

    private let token: Token
    private let adapter: ZcashAdapter

    private let stateSubject = PassthroughSubject<AdapterState, Never>()
    private let balanceSubject = PassthroughSubject<Decimal, Never>()

    private let disposeBag = DisposeBag()

    init(token: Token, adapter: ZcashAdapter) {
        self.token = token
        self.adapter = adapter

        super.init()

        adapter.balanceStateUpdatedObservable
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe { [weak self] in
                self?.sync(state: $0)
            }
            .disposed(by: disposeBag)

        adapter.balanceDataUpdatedObservable
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe { [weak self] in
                self?.updateBalanceSubject(balanceData: $0)
            }
            .disposed(by: disposeBag)
    }

    private func sync(state: AdapterState) {
        stateSubject.send(sendState(state))
    }

    private func sendState(_ state: AdapterState) -> AdapterState {
        state.syncing && adapter.areFundsSpendable ? .synced : state
    }

    private func updateBalanceSubject(balanceData: BalanceData) {
        // return all available balance
        let balance = max(0, balanceData.available)
        balanceSubject.send(balance)
    }
}

extension ZcashPreSendHandler: IPreSendHandler {
    var state: AdapterState {
        sendState(adapter.balanceState)
    }

    var statePublisher: AnyPublisher<AdapterState, Never> {
        stateSubject.eraseToAnyPublisher()
    }

    var balance: Decimal {
        max(0, adapter.balanceData.available)
    }

    var balancePublisher: AnyPublisher<Decimal, Never> {
        balanceSubject.eraseToAnyPublisher()
    }

    /// The one chain whose answer varies by address, so it narrows BlockchainType.memoType rather
    /// than reading it: a shielded address encrypts the memo on-chain, a transparent one carries no
    /// memo at all. Both are narrower than the chain-level .onChainPrivate and neither delivers, so
    /// the table stays conclusive for refusals.
    func memoType(address: String?) -> MemoType {
        guard let address, let addressType = try? adapter.validate(address: address, checkSendToSelf: true) else {
            return .none
        }

        return addressType == .shielded ? .onChainPrivate : .none
    }

    func sendData(amount: Decimal, address: String, memo: String?) -> SendDataResult {
        do {
            _ = try adapter.validate(address: address, checkSendToSelf: true)
        } catch {
            return .invalid(cautions: [CautionNew(text: error.smartDescription, type: .error)])
        }

        guard let recipient = adapter.recipient(from: address) else {
            return .invalid(cautions: [])
        }

        let sendData: SendData = .zcash(amount: amount, recipient: recipient, memo: memo)

        return .valid(sendData: sendData)
    }
}
#endif
