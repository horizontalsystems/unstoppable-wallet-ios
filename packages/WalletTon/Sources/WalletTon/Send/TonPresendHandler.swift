import Combine
import Foundation
import MarketKit
import RxSwift
import TonKit
import TonSwift
import WalletCore

class TonPreSendHandler: PreSendHandler {
    override class func instance(wallet: Wallet, address _: ResolvedAddress?) -> IPreSendHandler? {
        guard let adapter = TonPlugin.shared.adapterManager.adapter(for: wallet) as? ISendTonAdapter & IBalanceAdapter else { return nil }
        return TonPreSendHandler(token: wallet.token, adapter: adapter)
    }

    private let token: Token
    private let adapter: IBalanceAdapter

    private let stateSubject = PassthroughSubject<AdapterState, Never>()
    private let balanceSubject = PassthroughSubject<Decimal, Never>()

    private let disposeBag = DisposeBag()

    init(token: Token, adapter: IBalanceAdapter) {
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

extension TonPreSendHandler: IPreSendHandler {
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

    /// Chain-constant, so it reads the one table rather than restating it: a TON comment is a public
    /// payload (.onChainPublic).
    func memoType(address _: String?) -> MemoType {
        token.blockchainType.memoType
    }

    func sendData(amount: Decimal, address: String, memo: String?) -> SendDataResult {
        do {
            let address = try FriendlyAddress(string: address)
            return .valid(sendData: .ton(token: token, amount: amount, address: address, memo: memo))
        } catch {
            return .invalid(cautions: [CautionNew(text: error.smartDescription, type: .error)])
        }
    }
}
