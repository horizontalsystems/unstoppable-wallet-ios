import Combine
import Foundation
import MarketKit
import RxSwift
import WalletCore
import XrpKit

/// Asks the ledger what the destination demands, to shape the form: whether the RequireDestTag flag
/// makes the tag mandatory, and whether an issued token has a trust line to land on. Both are
/// permissive when the node does not answer, as Android (`XrpChainPlugin.sendExtraInput` leaves the
/// tag optional, `XrpAddressValidator` keeps a well-formed address valid): a blip while typing must
/// not lock the form. The two gates that must not pass on an unknown answer, a minimum first deposit
/// into an unfunded account and a required destination tag, live on the confirmation in
/// `XrpSendHelper.destinationError`, which is re-asked on every refresh. The trust line stays here
/// and stays permissive, as Android: an issued payment the recipient cannot accept costs the fee the
/// ledger burns, not the amount. Memo size is enforced by the kit.
class XrpPreSendHandler: PreSendHandler {
    override class func instance(wallet: Wallet, address: ResolvedAddress?) -> IPreSendHandler? {
        guard let adapter = XrpPlugin.shared.adapterManager.adapter(for: wallet) as? ISendXrpAdapter & IBalanceAdapter else { return nil }
        return XrpPreSendHandler(token: wallet.token, adapter: adapter, address: address?.address)
    }

    private let token: Token
    private let adapter: ISendXrpAdapter & IBalanceAdapter
    private let network: XrpKit.Network

    /// The address as entered, which the confirmation shows (Android `SendXrpViewModel`); the kit
    /// resolves it again on send.
    private var enteredAddress: String?
    private var destination: (classic: String, tag: UInt32?)?
    private var addressError: Error?

    /// nil while unknown: the node has not answered yet, or it failed to.
    private var requiresTag: Bool?
    private var canReceive: Bool?
    private var lookupTask: Task<Void, Never>?
    /// Bumped on every address change, so a lookup started for an earlier address never lands.
    private var lookupGeneration = 0

    private let stateSubject = PassthroughSubject<AdapterState, Never>()
    private let balanceSubject = PassthroughSubject<Decimal, Never>()
    private let destinationTagStateSubject = CurrentValueSubject<DestinationTagState, Never>(.optional)

    private let disposeBag = DisposeBag()

    init(token: Token, adapter: ISendXrpAdapter & IBalanceAdapter, address: String?) {
        self.token = token
        self.adapter = adapter
        network = XrpKitManager.network

        super.init()

        resolve(address: address)

        if let tag = destination?.tag {
            destinationTagStateSubject.send(.fixed(tag))
        }

        adapter.balanceStateUpdatedObservable
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe { [weak self] state in
                self?.stateSubject.send(state)
            }
            .disposed(by: disposeBag)

        adapter.balanceDataUpdatedObservable
            .observeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
            .subscribe { [weak self] balanceData in
                guard let self else { return }
                balanceSubject.send(spendable(available: balanceData.available))
            }
            .disposed(by: disposeBag)

        lookupDestination()
    }

    deinit {
        lookupTask?.cancel()
    }

    private func resolve(address: String?) {
        enteredAddress = address

        guard let address else {
            destination = nil
            addressError = nil
            return
        }

        do {
            destination = try XrpKit.Kit.resolveDestination(address: address, tag: nil, network: network)
            addressError = nil
        } catch {
            destination = nil
            addressError = error
        }
    }

    private func lookupDestination() {
        lookupTask?.cancel()
        lookupGeneration += 1

        guard let destination else { return }

        let generation = lookupGeneration

        lookupTask = Task { [weak self, adapter] in
            // asked separately, as the two Android call sites are: one node hiccup must not throw
            // away the other answer
            let requiresTag = try? await adapter.requiresDestinationTag(address: destination.classic)
            if Task.isCancelled {
                return
            }
            let canReceive = try? await adapter.canReceive(address: destination.classic)
            if Task.isCancelled {
                return
            }
            guard let self else { return }

            // checked and applied on main, where set(address:) runs, so a stale answer cannot
            // slip in between the check and the writes
            await MainActor.run {
                guard generation == self.lookupGeneration else { return }
                self.handle(requiresTag: requiresTag, canReceive: canReceive)
            }
        }
    }

    private func handle(requiresTag: Bool?, canReceive: Bool?) {
        self.requiresTag = requiresTag
        self.canReceive = canReceive

        // Always publish, even when the value does not change: this is the signal the form waits on
        // to recompute. Returning early for a pinned tag left the send button dead whenever the
        // amount had been typed before the node answered.
        if case let .fixed(tag) = destinationTagStateSubject.value {
            // a tag packed in the X-address stays pinned whatever the account says
            destinationTagStateSubject.send(.fixed(tag))
        } else {
            destinationTagStateSubject.send(requiresTag == true ? .required : .optional)
        }
    }

    /// What the form may actually offer: the fee is paid in XRP on top of the amount, so a native
    /// send of the whole spendable balance would always fail the fee check (Android
    /// `XrpAdapter.maxSendableBalance`). An issued token is not reduced: its fee is a separate asset.
    private func spendable(available: Decimal) -> Decimal {
        guard token.type.isNative else {
            return available
        }

        return max(0, available - adapter.fee)
    }

    private func invalid(_ issue: AddressValidationIssue) -> SendDataResult {
        .invalid(cautions: [CautionNew(issue)])
    }
}

extension XrpPreSendHandler: IPreSendHandler {
    var state: AdapterState {
        adapter.balanceState
    }

    var statePublisher: AnyPublisher<AdapterState, Never> {
        stateSubject.eraseToAnyPublisher()
    }

    var balance: Decimal {
        spendable(available: adapter.balanceData.available)
    }

    var balancePublisher: AnyPublisher<Decimal, Never> {
        balanceSubject.eraseToAnyPublisher()
    }

    /// No memo on the XRP form, as Android: the tag is the recipient-facing field.
    func memoType(address _: String?) -> MemoType {
        .none
    }

    var destinationTagState: DestinationTagState {
        destinationTagStateSubject.value
    }

    var destinationTagStatePublisher: AnyPublisher<DestinationTagState, Never> {
        destinationTagStateSubject.eraseToAnyPublisher()
    }

    func sendData(amount: Decimal, address: String, memo: String?) -> SendDataResult {
        sendData(amount: amount, address: address, memo: memo, destinationTagInput: "")
    }

    // Defensive: not a deposit path on XRP. This handler pays the address it was built for, so the default
    // (sendData with `address` ignored) would silently pay the form's recipient instead of the
    // deposit address. The deposit goes through the attachment overload below.
    func depositSendData(amount _: Decimal, address _: String, memo _: String?) -> SendDataResult {
        .invalid(cautions: [])
    }

    /// To the deposit address itself, with the provider's tag in the Payment's DestinationTag.
    func depositSendData(amount: Decimal, address: String, attachment: USwapMultiSwapApi.Attachment?, settings _: PreSendSettingsSnapshot?) throws -> SendDataResult {
        try .valid(sendData: XrpSendHelper.depositSendData(token: token, amount: amount, depositAddress: address, attachment: attachment))
    }

    func sendData(amount: Decimal, address _: String, memo _: String?, destinationTagInput: String) -> SendDataResult {
        guard let destination else {
            guard let addressError else {
                return invalid(.invalidAddress)
            }

            return invalid(.custom(title: nil, text: addressError.smartDescription))
        }

        // as Tron: the ledger refuses a payment to the sending account (temREDUNDANT), so refuse it
        // here; compared on the classic address so an own X-address is caught too
        guard destination.classic != adapter.address else {
            return invalid(.ownAddress(coinCode: token.coin.code))
        }

        let tag: UInt32?
        if let fixed = destination.tag {
            tag = fixed
        } else {
            let input = destinationTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if input.isEmpty {
                tag = nil
            } else if let parsed = DestinationTag.parse(input) {
                tag = parsed
            } else {
                // the form already shows the invalid-tag text under the tag input
                return .invalid(cautions: [])
            }
        }

        // a definite "no" is a property of the address, so it belongs here; an unknown answer is not
        if requiresTag == true, tag == nil {
            return invalid(.custom(title: XrpText.destinationTag, text: String(localized: "send.xrp.destination_tag.required", bundle: .module)))
        }

        if !token.type.isNative, canReceive == false {
            return invalid(.custom(title: String(localized: "send.stellar.no_trustline.title", bundle: .module), text: String(localized: "send.stellar.no_trustline.description", bundle: .module)))
        }

        // the entered address, not the classic one: an X-address stays as typed, with its tag beside it
        let address = enteredAddress ?? destination.classic
        return .valid(sendData: .xrp(token: token, data: .payment(amount: amount, address: address), destinationTag: tag))
    }

    func set(address: String?) {
        lookupTask?.cancel()
        lookupGeneration += 1
        requiresTag = nil
        canReceive = nil

        resolve(address: address)
        destinationTagStateSubject.send(destination?.tag.map { .fixed($0) } ?? .optional)

        lookupDestination()
    }
}
