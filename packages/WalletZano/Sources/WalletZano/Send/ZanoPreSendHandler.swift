import Combine
import Foundation
import MarketKit
import RxSwift
import SwiftUI
import WalletCore
import ZanoKit

class ZanoPreSendHandler: PreSendHandler {
    override class func instance(wallet: Wallet, address _: ResolvedAddress?) -> IPreSendHandler? {
        guard let adapter = ZanoPlugin.shared.adapterManager.adapter(for: wallet) as? ZanoAdapter else { return nil }
        return ZanoPreSendHandler(token: wallet.token, baseToken: adapter.baseToken, adapter: adapter)
    }

    private let token: Token
    private let baseToken: Token // same as token for native ZANO
    private let adapter: IBalanceAdapter

    private let stateSubject = PassthroughSubject<AdapterState, Never>()
    private let balanceSubject = PassthroughSubject<Decimal, Never>()

    private let disposeBag = DisposeBag()

    init(token: Token, baseToken: Token, adapter: IBalanceAdapter) {
        self.token = token
        self.baseToken = baseToken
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

extension ZanoPreSendHandler: IPreSendHandler {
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

    /// Chain-constant, so it reads the one table rather than restating it: a Zano memo is the
    /// transfer's encrypted comment (.onChainPrivate).
    func memoType(address _: String?) -> MemoType {
        token.blockchainType.memoType
    }

    func sendData(amount: Decimal, address: String, memo: String?) -> SendDataResult {
        if !ZanoAdapter.isValidAddress(address) {
            return .invalid(cautions: [CautionNew(text: "send.address.invalid_address".localized, type: .error)])
        }

        let zanoAmount: ZanoSendAmount
        if amount == adapter.balanceData.available {
            zanoAmount = .all(amount)
        } else {
            zanoAmount = .value(amount)
        }

        if case .zanoAsset = token.type {
            return .valid(sendData: .zanoAsset(token: token, baseToken: baseToken, amount: zanoAmount, address: address, memo: memo))
        }

        return .valid(sendData: .zano(token: token, amount: zanoAmount, address: address, memo: memo))
    }
}
