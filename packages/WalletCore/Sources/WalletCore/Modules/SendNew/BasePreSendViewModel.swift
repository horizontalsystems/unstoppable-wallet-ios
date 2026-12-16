import Combine
import Foundation
import MarketKit

/// The chain-agnostic form state shared by the Standard and Private tabs of PreSendView:
/// amount/fiat input, recipient address, balance and adapter state. Subclasses decide how `sendData` is built.
public class BasePreSendViewModel: ObservableObject {
    let wallet: Wallet
    let handler: IPreSendHandler?
    /// the wallet's step before spending, such as shielding transparent ZEC; shared by the tabs like `handler`
    let spendStepHandler: ISpendStepHandler?

    /// Overrides the input token's decimals when rounding percent/max and fiat-derived amounts.
    private let customDecimals: Int?

    private let currencyManager = Core.shared.currencyManager
    private let marketKit = Core.shared.marketKit
    private let contactManager = Core.shared.contactManager
    private let reachabilityManager = Core.shared.reachabilityManager

    var cancellables = Set<AnyCancellable>()
    private var coinPriceCancellable: AnyCancellable?

    @Published var currency: Currency
    @Published private(set) var isReachable: Bool

    public var amount: Decimal? {
        didSet {
            guard !applyingInput else {
                return
            }

            mutateInput(amountAssigned: true) { $0.setAmount(amount, tokenMode: false, context: inputContext) }
        }
    }

    @Published public var amountString: String = "" {
        didSet {
            guard !applyingInput else {
                return
            }

            mutateInput { $0.setAmountString(amountString, context: inputContext) }
        }
    }

    @Published private(set) var fiatAmount: Decimal?

    @Published var fiatAmountString: String = "" {
        didSet {
            guard !applyingInput else {
                return
            }

            mutateInput { $0.setFiatAmountString(fiatAmountString, context: inputContext) }
        }
    }

    @Published var coinPrice: CoinPrice? {
        didSet {
            mutateInput { $0.rateChanged(context: inputContext) }
        }
    }

    @Published public private(set) var adapterState: AdapterState?
    @Published public private(set) var availableBalance: Decimal?
    @Published var spendStep: SpendStep?

    /// The amount / fiat input rules; its values are mirrored into the published properties above
    private var input = AmountInputState()
    /// set while `mutateInput` writes the mirrored properties, so their observers do not feed them back
    private var applyingInput = false

    @Published private(set) var resolvedAddress: ResolvedAddress?
    @Published private(set) var contactName: String?
    @Published public internal(set) var sendData: ExtendedSendData?
    @Published public var cautions = [CautionNew]()

    /// `initialInputToken` is the token `inputToken` resolves to at construction time; the coin price is
    /// subscribed for it up front. Nil means no token is chosen yet, so no price is subscribed.
    init(wallet: Wallet, handler: IPreSendHandler?, spendStepHandler: ISpendStepHandler? = nil, predefinedAddress: ResolvedAddress?, amount: Decimal?, initialInputToken: Token?, customDecimals: Int? = nil) {
        self.wallet = wallet
        self.handler = handler
        self.spendStepHandler = spendStepHandler
        self.customDecimals = customDecimals
        resolvedAddress = predefinedAddress

        currency = currencyManager.baseCurrency
        isReachable = reachabilityManager.isReachable

        defer {
            if let amount {
                // A predefined amount may be more precise than the input token allows
                self.amount = initialInputToken.map { amount.roundedDown(decimal: $0.decimals) } ?? amount
            }
        }

        currencyManager.$baseCurrency
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.currency = $0 }
            .store(in: &cancellables)

        reachabilityManager.$isReachable
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isReachable = $0 }
            .store(in: &cancellables)

        // Not `inputToken`: an overridable member must not be read before the subclass is initialized.
        subscribeCoinPrice(token: initialInputToken)

        if let handler {
            adapterState = handler.state
            availableBalance = handler.balance

            handler.statePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.adapterState = $0 }
                .store(in: &cancellables)

            handler.balancePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.availableBalance = $0 }
                .store(in: &cancellables)

            handler.settingsModifiedPublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.syncSendData() }
                .store(in: &cancellables)
        }

        spendStepHandler?.updatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncSpendStep() }
            .store(in: &cancellables)

        syncContactName()
        mutateInput { $0.rateChanged(context: inputContext) }
    }

    /// The amount the step is asked for is the one leaving the wallet; a tab denominated in another token overrides it.
    func syncSpendStep() {
        spendStep = amount.flatMap { spendStepHandler?.step(amount: $0) }
    }

    func set(address: ResolvedAddress?) {
        guard address != resolvedAddress else {
            return
        }

        resolvedAddress = address
        syncContactName()
        didChangeAddress()
        syncSendData()
    }

    /// Hook for subclasses, called after the address changes and before `syncSendData()`.
    func didChangeAddress() {}

    func syncSendData() {
        sendData = nil
    }

    /// The token the amount/fiat input is denominated in. Nil means no token is chosen yet.
    var inputToken: Token? {
        token
    }

    /// The fraction-digit limit of the amount input.
    var inputDecimals: Int {
        inputToken?.decimals ?? AmountInputValidator.defaultMaxDecimals
    }

    /// The token whose chain the recipient address belongs to. Nil means no token is chosen yet.
    var addressToken: Token? {
        token
    }

    /// The recipient row's content
    var recipient: SendRecipientView.Recipient {
        guard let resolvedAddress else {
            return .placeholder("send.address_placeholder".localized)
        }

        let risky = !resolvedAddress.issueTypes.isEmpty

        if let contactName {
            return .contact(name: contactName, address: resolvedAddress.address, risky: risky)
        }

        return .address(resolvedAddress.address, risky: risky)
    }

    /// Why the address picker is opened: decides which Zcash address the other wallets offer.
    var addressWalletsPurpose: OtherWalletAddresses.Purpose {
        .send
    }

    /// The source address for the address picker's self-send check.
    var addressFromAddress: String? {
        Core.shared.adapterManager.depositAdapter(for: wallet)?.receiveAddress.address
    }

    var balancePercents: [Int] {
        [25, 50, 75]
    }

    var maxAmountEnabled: Bool {
        true
    }

    /// Applied to the typed amount before it is compared with and assigned to `amount`.
    func roundedInput(_ amount: Decimal?) -> Decimal? {
        amount
    }

    /// A tab's own input error that blocks the send, checked once amount and address are in place
    var formError: String? {
        nil
    }

    var buttonState: PreSendButtonState {
        let title: String
        var style: ThemeButton.Style = .primary
        var disabled = true
        var showProgress = false
        var identifier = TestTags.sendNext

        if !isReachable {
            title = "alert.no_internet".localized
        } else if adapterState == nil {
            title = "send.token_not_enabled".localized
        } else if let adapterState, adapterState.syncing {
            title = "send.token_syncing".localized
            showProgress = true
        } else if let adapterState, !adapterState.isSynced {
            title = "send.token_not_synced".localized
        } else if amount == nil {
            title = "send.enter_amount".localized
        } else if let spendStep {
            // asked before the balance check: the step covers the amounts between spendable and available
            switch spendStep {
            case let .required(stepTitle):
                title = stepTitle
                style = .secondary
                identifier = TestTags.sendAction
                disabled = false
            case let .pending(stepTitle, _):
                title = stepTitle
                showProgress = true
                identifier = TestTags.sendAction
            }
        } else if let availableBalance, let amount, amount > availableBalance {
            title = "send.insufficient_balance".localized
        } else if resolvedAddress == nil {
            title = "send.address.enter_address".localized
        } else if let formError {
            title = formError
        } else {
            title = "send.next_button".localized
            disabled = sendData == nil
        }

        return PreSendButtonState(title: title, disabled: disabled, showProgress: showProgress, style: style, identifier: identifier)
    }

    /// Starts over with this token's price: a missing, expired or non-positive one is no rate. Accepted updates then
    /// fill or replace it; the others are ignored, so a held rate stays until the token changes.
    func subscribeCoinPrice(token: Token?) {
        coinPriceCancellable = nil

        guard let token else {
            coinPrice = nil
            return
        }

        coinPrice = marketKit.freshCoinPrice(coinUid: token.coin.uid, currencyCode: currency.code)
        coinPriceCancellable = marketKit.freshCoinPricePublisher(coinUid: token.coin.uid, currencyCode: currency.code)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] price in self?.coinPrice = price }
    }

    public func setAmountIn(percent: Int) {
        if !maxAmountEnabled, percent == 100 {
            return
        }

        if percent != 100, !balancePercents.contains(percent) {
            return
        }

        guard let availableBalance else {
            return
        }

        let amount = availableBalance * Decimal(percent) / 100
        let rounded = (customDecimals ?? inputToken?.decimals).map { amount.roundedDown(decimal: $0) } ?? amount

        mutateInput(amountAssigned: true) { $0.setAmount(rounded, tokenMode: true, context: inputContext) }
    }

    /// Clears the field being typed in: the fiat amount in fiat mode (which clears the amount through the sync), the amount otherwise.
    public func clearAmountIn() {
        mutateInput { $0.clear(context: inputContext) }
    }

    /// Back to token mode with both amounts empty, for a change of the input token: unlike `clearAmountIn()`,
    /// fiat mode is never carried over to the new token.
    func resetAmountInput() {
        mutateInput { $0.reset(context: inputContext) }
    }

    /// Takes over the other tab's recipient and amount, for a tab switch: the address is set only when it differs,
    /// so a plain switch back keeps the tab's own address-dependent fields
    /// The address moves only when both tabs agree. When the other tab refuses to give its address, this tab shows no
    /// recipient; when only this tab refuses to take it (it would drop its own memo or tag), this tab keeps its own.
    func adoptInput(from other: BasePreSendViewModel) {
        let given = other.carriesAddress(to: self)

        if given, carriesAddress(to: other) {
            set(address: other.resolvedAddress)
        } else if !given {
            set(address: nil)
        }

        mutateInput { $0.adopt(other.input, context: inputContext) }
    }

    /// Whether a tab switch may move an address between this tab and `target`, in either direction
    func carriesAddress(to _: BasePreSendViewModel) -> Bool {
        true
    }

    private var inputContext: AmountInputState.Context {
        .init(rate: coinPrice?.value, decimals: customDecimals ?? inputToken?.decimals, roundInput: { [unowned self] in roundedInput($0) })
    }

    /// Runs `body` on the input and mirrors what changed into the published properties. A changed amount, or one
    /// assigned by code, re-syncs the send data and the spend step.
    private func mutateInput(amountAssigned: Bool = false, _ body: (inout AmountInputState) -> Void) {
        let oldAmount = input.amount
        var input = input
        body(&input)
        self.input = input

        applyingInput = true

        if amount != input.amount {
            amount = input.amount
        }

        if amountString != input.amountString {
            amountString = input.amountString
        }

        if fiatAmount != input.fiatAmount {
            fiatAmount = input.fiatAmount
        }

        if fiatAmountString != input.fiatAmountString {
            fiatAmountString = input.fiatAmountString
        }

        applyingInput = false

        if oldAmount != input.amount || amountAssigned {
            syncSendData()
            syncSpendStep()
        }
    }

    private func syncContactName() {
        guard let addressToken else {
            contactName = nil
            return
        }

        contactName = resolvedAddress.flatMap { contactManager.name(blockchainType: addressToken.blockchainType, address: $0.address) }
    }
}

public extension BasePreSendViewModel {
    var token: Token {
        wallet.token
    }
}

public extension BasePreSendViewModel {
    struct ExtendedSendData {
        public let sendData: SendData
        public let address: String?
    }
}

struct PreSendButtonState {
    let title: String
    let disabled: Bool
    let showProgress: Bool
    /// the wallet's own step (shield ZEC) is secondary like "Enable coin", not the primary Next
    var style: ThemeButton.Style = .primary
    var identifier: String = TestTags.sendNext
}
