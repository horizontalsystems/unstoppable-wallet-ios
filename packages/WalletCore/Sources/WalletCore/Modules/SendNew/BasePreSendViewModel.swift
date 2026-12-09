import Combine
import Foundation
import MarketKit

/// The chain-agnostic form state shared by the Standard, Private and Cross Pay tabs of PreSendView:
/// amount/fiat input, recipient address, balance and adapter state. Subclasses decide how `sendData` is
/// built, and may denominate the amount and the recipient in a token other than the wallet's.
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
            syncFiatAmount()
            syncSendData()
            syncSpendStep()

            var amount = AmountDecimalParser.parseAnyDecimal(from: amountString)

            if amount == 0 {
                amount = nil
            }

            if amount != self.amount {
                amountString = AmountDecimalParser.string(from: self.amount)
            }
        }
    }

    @Published public var amountString: String = "" {
        didSet {
            var amount = AmountDecimalParser.parseAnyDecimal(from: amountString)

            if amount == 0 {
                amount = nil
            }

            amount = roundedInput(amount)

            guard amount != self.amount else {
                return
            }

            enteringFiat = false

            self.amount = amount
        }
    }

    @Published var fiatAmount: Decimal? {
        didSet {
            syncAmount()

            let amount = AmountDecimalParser.parseAnyDecimal(from: fiatAmountString)?.rounded(decimal: 2)

            if amount != fiatAmount {
                fiatAmountString = AmountDecimalParser.string(from: fiatAmount)
            }
        }
    }

    @Published var fiatAmountString: String = "" {
        didSet {
            let amount = AmountDecimalParser.parseAnyDecimal(from: fiatAmountString)?.rounded(decimal: 2)

            guard amount != fiatAmount else {
                return
            }

            enteringFiat = true

            fiatAmount = amount
        }
    }

    @Published var coinPrice: CoinPrice? {
        didSet {
            // the rate is gone while the fiat amount is typed: switch to the token amount and keep its last value;
            // the sync below then empties the fiat amount without touching the amount
            if coinPrice == nil, enteringFiat {
                enteringFiat = false
            }

            syncFiatAmount()

            // a lone decimal separator parses to nil, so the sync leaves it behind: no rate, no fiat text.
            // `fiatAmount` is nil here, so the string's `didSet` stops at its guard. The token field is left alone.
            if coinPrice == nil, !fiatAmountString.isEmpty {
                fiatAmountString = ""
            }
        }
    }

    @Published public private(set) var adapterState: AdapterState?
    @Published public private(set) var availableBalance: Decimal?
    @Published var spendStep: SpendStep?

    private var enteringFiat = false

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
        syncFiatAmount()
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

        enteringFiat = false

        let amount = availableBalance * Decimal(percent) / 100

        if let decimals = customDecimals ?? inputToken?.decimals {
            self.amount = amount.roundedDown(decimal: decimals)
        } else {
            self.amount = amount
        }
    }

    /// Clears the field being typed in: the fiat amount in fiat mode (which clears the amount through the sync), the amount otherwise.
    public func clearAmountIn() {
        if enteringFiat {
            fiatAmountString = ""
        } else {
            amountString = ""
        }

        clearUnparsedStrings()
    }

    /// Back to token mode with both amounts empty, for a change of the input token: unlike `clearAmountIn()`,
    /// fiat mode is never carried over to the new token.
    func resetAmountInput() {
        enteringFiat = false
        amountString = ""
        fiatAmount = nil
        fiatAmountString = ""
    }

    /// Empties a field whose text holds no value, such as a lone decimal separator, which the syncs never rewrite.
    /// With the value already nil the string's own `didSet` stops at its guard: no mode switch, no other amount touched.
    private func clearUnparsedStrings() {
        if amount == nil, !amountString.isEmpty {
            amountString = ""
        }

        if fiatAmount == nil, !fiatAmountString.isEmpty {
            fiatAmountString = ""
        }
    }

    private func syncAmount() {
        guard enteringFiat else {
            return
        }

        guard let coinPrice, let fiatAmount else {
            amount = nil
            return
        }

        let amount = fiatAmount / coinPrice.value

        if let decimals = customDecimals ?? inputToken?.decimals {
            self.amount = amount.roundedDown(decimal: decimals)
        } else {
            self.amount = amount
        }
    }

    private func syncFiatAmount() {
        guard !enteringFiat else {
            return
        }

        guard let coinPrice, let amount else {
            fiatAmount = nil
            return
        }

        fiatAmount = (amount * coinPrice.value).rounded(decimal: 2)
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
