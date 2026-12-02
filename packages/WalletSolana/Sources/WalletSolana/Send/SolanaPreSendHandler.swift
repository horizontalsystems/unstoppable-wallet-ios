import Combine
import Foundation
import MarketKit
import RxSwift
import SolanaKit
import WalletCore

class SolanaPreSendHandler: PreSendHandler {
    override class func instance(wallet: Wallet, address _: ResolvedAddress?) -> IPreSendHandler? {
        guard let adapter = SolanaPlugin.shared.adapterManager.adapter(for: wallet) as? ISendSolanaAdapter & IBalanceAdapter else { return nil }
        return SolanaPreSendHandler(token: wallet.token, adapter: adapter)
    }

    private let token: Token
    private let adapter: ISendSolanaAdapter & IBalanceAdapter

    private let stateSubject = PassthroughSubject<AdapterState, Never>()
    private let balanceSubject = PassthroughSubject<Decimal, Never>()

    private let disposeBag = DisposeBag()

    init(token: Token, adapter: ISendSolanaAdapter & IBalanceAdapter) {
        self.token = token
        self.adapter = adapter

        super.init()

        adapter.balanceStateUpdatedObservable
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe { [weak self] state in
                self?.stateSubject.send(state)
            }
            .disposed(by: disposeBag)

        adapter.balanceDataUpdatedObservable
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe { [weak self] balanceData in
                self?.balanceSubject.send(balanceData.available)
            }
            .disposed(by: disposeBag)
    }
}

extension SolanaPreSendHandler: IPreSendHandler {
    var state: AdapterState {
        adapter.balanceState
    }

    var statePublisher: AnyPublisher<AdapterState, Never> {
        stateSubject.eraseToAnyPublisher()
    }

    var balance: Decimal {
        adapter.balanceData.available
    }

    var balancePublisher: AnyPublisher<Decimal, Never> {
        balanceSubject.eraseToAnyPublisher()
    }

    /// Chain-constant, so it reads the one table rather than restating it: nothing on this path
    /// carries the memo to the chain (.none).
    func memoType(address _: String?) -> MemoType {
        token.blockchainType.memoType
    }

    func sendData(amount: Decimal, address: String, memo: String?) -> SendDataResult {
        do {
            _ = try SolanaKit.Address(address)
            return .valid(sendData: .solana(token: token, amount: amount, address: address, memo: memo))
        } catch {
            return .invalid(cautions: [CautionNew(text: error.smartDescription, type: .error)])
        }
    }
}
