import Combine
import Foundation
import MarketKit
import MoneroKit
import RxSwift
import WalletCore

class MoneroPreSendHandler: PreSendHandler {
    override class func instance(wallet: Wallet, address _: ResolvedAddress?) -> IPreSendHandler? {
        guard let adapter = MoneroPlugin.shared.adapterManager.adapter(for: wallet) as? MoneroAdapter else { return nil }
        return MoneroPreSendHandler(token: wallet.token, adapter: adapter)
    }

    let token: Token
    private let adapter: MoneroAdapter

    // syncOutputs runs only on this queue so two refreshes can never interleave; the lock
    // guards the stored state because SwiftUI view models read it from the main thread.
    private let syncQueue = DispatchQueue(label: "\(MoneroPlugin.shared.appLabel).monero-pre-send-handler", qos: .userInitiated)
    private let stateLock = NSLock()
    private var _allOutputs = [MoneroKit.UnspentOutput]()
    private var _transactionTimestamps = [String: Int]()
    private var _customOutputs: [MoneroKit.UnspentOutput]?

    var allOutputs: [MoneroKit.UnspentOutput] {
        stateLock.withLock { _allOutputs }
    }

    /// The outputs and the timestamps of their transactions, read in one step, so both come from the same sync.
    var outputsWithTimestamps: (outputs: [MoneroKit.UnspentOutput], timestamps: [String: Int]) {
        stateLock.withLock { (_allOutputs, _transactionTimestamps) }
    }

    /// nil = automatic input selection by the wallet
    var customOutputs: [MoneroKit.UnspentOutput]? {
        stateLock.withLock { _customOutputs }
    }

    /// Picks the current outputs whose key images are in `keyImages`, in one locked step, so a sync that replaces the
    /// outputs meanwhile cannot mix two lists. nil, or no matching output, returns to automatic selection (nil). The
    /// balance and the modified flag are published on the calling thread, after the lock, before it returns.
    func selectOutputs(keyImages: Set<String>?) {
        stateLock.withLock {
            guard let keyImages else {
                _customOutputs = nil
                return
            }

            let selected = _allOutputs.filter { keyImages.contains($0.keyImage) }
            _customOutputs = selected.isEmpty ? nil : selected
        }

        balanceSubject.send(availableBalance)
        settingsModifiedSubject.send(settingsModified)
    }

    /// Picks every current output as an explicit selection, in one locked step, so a sync that replaces the outputs
    /// meanwhile cannot mix two lists. With no outputs the selection is an empty explicit list (a balance of 0, so no
    /// send), not the automatic one; resetting the selection returns to automatic. The balance and the modified flag
    /// are published on the calling thread, after the lock, before it returns.
    func selectAllOutputs() {
        stateLock.withLock { _customOutputs = _allOutputs }

        balanceSubject.send(availableBalance)
        settingsModifiedSubject.send(settingsModified)
    }

    private let stateSubject = PassthroughSubject<AdapterState, Never>()
    private let balanceSubject = PassthroughSubject<Decimal, Never>()
    private let settingsModifiedSubject = PassthroughSubject<Bool, Never>()

    private let disposeBag = DisposeBag()

    init(token: Token, adapter: MoneroAdapter) {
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
            .observeOn(SerialDispatchQueueScheduler(queue: syncQueue, internalSerialQueueName: "\(MoneroPlugin.shared.appLabel).monero-pre-send-handler-rx"))
            .subscribe { [weak self] _ in
                self?.syncOutputs()
                if let self {
                    balanceSubject.send(availableBalance)
                }
            }
            .disposed(by: disposeBag)

        syncQueue.async { [weak self] in
            self?.syncOutputs()
            if let self {
                balanceSubject.send(availableBalance)
            }
        }
    }

    /// Runs on syncQueue only: output enumeration takes the wallet mutex.
    /// A failed read keeps the last outputs and the user's selection: an empty list would prune the selection.
    private func syncOutputs() {
        guard let unspentOutputs = try? adapter.unspentOutputs() else {
            return
        }

        let outputs = unspentOutputs.filter(\.spendable)
        // A failed read keeps the dates the outputs were labelled with.
        let timestamps = try? adapter.transactionTimestamps()

        var prunedSelection = false

        stateLock.lock()
        _allOutputs = outputs
        if let timestamps {
            _transactionTimestamps = timestamps
        }

        // Prune selections referencing outputs that disappeared during sync
        if let custom = _customOutputs {
            let validKeyImages = Set(outputs.map(\.keyImage))
            let pruned = custom.filter { validKeyImages.contains($0.keyImage) }
            if pruned.count != custom.count {
                _customOutputs = pruned
                prunedSelection = true
            }
        }
        stateLock.unlock()

        if prunedSelection {
            balanceSubject.send(availableBalance)
            settingsModifiedSubject.send(settingsModified)
        }
    }

    var availableBalance: Decimal {
        if let customOutputs {
            return Decimal(customOutputs.reduce(0) { $0 + $1.amount }) / adapter.coinRate
        }

        return adapter.balanceData.available
    }

    func subaddress(index: Int) -> String? {
        adapter.subaddress(index: index)
    }
}

extension MoneroPreSendHandler: IPreSendHandler {
    var blockchainType: BlockchainType? {
        token.blockchainType
    }

    var hasSettings: Bool {
        true
    }

    /// The host's `PreSendSettingsUI` supplies the output selection screen.
    var hasBuiltInSettingsView: Bool {
        false
    }

    var state: AdapterState {
        adapter.balanceState
    }

    var statePublisher: AnyPublisher<AdapterState, Never> {
        stateSubject.eraseToAnyPublisher()
    }

    var balance: Decimal {
        availableBalance
    }

    var balancePublisher: AnyPublisher<Decimal, Never> {
        balanceSubject.eraseToAnyPublisher()
    }

    var settingsModified: Bool {
        customOutputs != nil
    }

    var settingsModifiedPublisher: AnyPublisher<Bool, Never> {
        settingsModifiedSubject.eraseToAnyPublisher()
    }

    /// Chain-constant, so it reads the one table rather than restating it: a Monero memo is a local
    /// wallet note (.local).
    func memoType(address _: String?) -> MemoType {
        token.blockchainType.memoType
    }

    func sendData(amount: Decimal, address: String, memo: String?) -> SendDataResult {
        if !MoneroKit.Kit.isValid(address: address, networkType: MoneroAdapter.networkType) {
            return .invalid(cautions: [CautionNew(.invalidAddress)])
        }

        // Spending the whole available balance is a sweep; with a custom selection the
        // available balance is the selection sum, so the sweep covers exactly those outputs.
        let moneroAmount: MoneroSendAmount
        if amount == availableBalance {
            moneroAmount = .all(amount)
        } else {
            moneroAmount = .value(amount)
        }

        return .valid(sendData: .monero(token: token, amount: moneroAmount, address: address, memo: memo, selectedKeyImages: customOutputs.map { $0.map(\.keyImage) }))
    }

    /// A deposit to a provider is always an exact amount, never a send of everything: the provider was told the
    /// amount, and a send of everything delivers what the fee leaves of it. A deposit of the whole balance is
    /// therefore refused for want of funds, by the estimate or by the build.
    func depositSendData(amount: Decimal, address: String, memo: String?) -> SendDataResult {
        if !MoneroKit.Kit.isValid(address: address, networkType: MoneroAdapter.networkType) {
            return .invalid(cautions: [CautionNew(.invalidAddress)])
        }

        return .valid(sendData: .monero(token: token, amount: .value(amount), address: address, memo: memo, selectedKeyImages: customOutputs.map { $0.map(\.keyImage) }))
    }
}
