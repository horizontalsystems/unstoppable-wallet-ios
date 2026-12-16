import Combine
import Foundation
import MarketKit
import SwiftUI

/// The CrossPay tab of the Swap screen: the amount and the recipient are in the token the RECIPIENT receives
/// (`tokenOut`), priced live in the token the user pays with (`tokenIn`). Both tokens are chosen by the user. The
/// quote is display-only: the confirmation screen commits its own order, building the deposit transfer from a
/// snapshot of the pay wallet's send settings taken here, on the main thread.
final class CrossPayViewModel: ObservableObject {
    private static let quoteDebounce: TimeInterval = 0.5

    private let service: CrossPayService?
    private let currencyManager = Core.shared.currencyManager
    private let marketKit = Core.shared.marketKit
    private let walletManager = Core.shared.walletManager
    private let adapterManager = Core.shared.adapterManager
    private let contactManager = Core.shared.contactManager

    /// no token was given on creation: the receive token is the default one, resolved again until it is set
    private let resolvesDefaultTokenOut: Bool

    private var cancellables = Set<AnyCancellable>()
    private var payCancellables = Set<AnyCancellable>()
    private var coinPriceCancellable: AnyCancellable?
    private var quoteTask: Task<Void, Never>?
    private var currentAccountId: String?
    private var assetsSyncRequested = false
    /// the adapter the pay handler was built from: a rebuilt adapter needs a new handler
    private weak var payAdapter: AnyObject?

    /// Sends when the active account changes: the host pops a confirmation pushed for the previous account
    let accountChangedSubject = PassthroughSubject<Void, Never>()

    /// Whether the tab is offered at all
    @Published private(set) var isAvailable: Bool
    @Published private(set) var isReachable: Bool
    @Published var currency: Currency

    @Published private(set) var tokenOut: Token?

    /// Sheet binding for the receive token selector; the reset logic runs once in `onSelect(tokenOut:)`
    @Published var selectedTokenOut: Token? {
        didSet {
            if let selectedTokenOut {
                onSelect(tokenOut: selectedTokenOut)
            }
        }
    }

    @Published private(set) var tokenIn: Token?

    /// Sheet binding for the pay token selector
    @Published var selectedTokenIn: Token? {
        didSet {
            if let selectedTokenIn {
                onSelect(tokenIn: selectedTokenIn)
            }
        }
    }

    @Published private(set) var input = AmountInputState()

    @Published private(set) var coinPrice: CoinPrice? {
        didSet {
            mutateInput { $0.rateChanged(context: inputContext) }
        }
    }

    @Published private(set) var resolvedAddress: ResolvedAddress?
    @Published private(set) var contactName: String?

    @Published private(set) var quoteState: CrossPayQuoteState? {
        didSet {
            syncSendData()
            syncSpendStep()
        }
    }

    private(set) var payWallet: Wallet?
    private var payHandler: IPreSendHandler?
    private(set) var paySpendStepHandler: ISpendStepHandler?
    @Published private(set) var payBalance: Decimal?
    @Published private(set) var payAdapterState: AdapterState?
    @Published private(set) var spendStep: SpendStep?

    @Published private(set) var sendData: BasePreSendViewModel.ExtendedSendData?

    /// `tokenIn` is the pay token, `tokenOut` the receive token. With neither, the receive token is the first
    /// popular token CrossPay can deliver and the pay token is left to the user.
    init(tokenIn: Token? = nil, tokenOut: Token? = nil, service: CrossPayService? = Core.crossPayService) {
        self.service = service
        resolvesDefaultTokenOut = tokenIn == nil && tokenOut == nil
        isAvailable = service != nil && AppStateManager.instance.swapEnabled
        isReachable = Core.shared.reachabilityManager.isReachable
        currency = currencyManager.baseCurrency
        currentAccountId = walletManager.activeWalletData.account?.id

        currencyManager.$baseCurrency
            .receive(on: DispatchQueue.main)
            .sink { [weak self] currency in
                self?.handle(currency: currency)
            }
            .store(in: &cancellables)

        Core.shared.reachabilityManager.$isReachable
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handle(isReachable: $0) }
            .store(in: &cancellables)

        walletManager.activeWalletDataUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.handle(walletData: $0) }
            .store(in: &cancellables)

        adapterManager.adapterDataReadyPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.onAdaptersReady() }
            .store(in: &cancellables)

        // Until the asset map lands a pending quote stays in Loading and is re-scheduled here. The sync itself
        // starts when the tab is first shown (`syncAssetsIfRequired()`).
        service?.assetsSyncPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.onAssetsSync() }
            .store(in: &cancellables)

        AppStateManager.instance.$swapEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncAvailable() }
            .store(in: &cancellables)

        // didSet does not fire from the class's own init, so the selections are applied directly
        if let tokenIn {
            selectedTokenIn = tokenIn
            onSelect(tokenIn: tokenIn)
        }

        let initialTokenOut = tokenOut ?? (tokenIn == nil ? defaultTokenOut() : Self.popularTokenOut(tokenIn: tokenIn))

        if let initialTokenOut {
            selectedTokenOut = initialTokenOut
            onSelect(tokenOut: initialTokenOut)
        }
    }

    deinit {
        quoteTask?.cancel()
    }

    var amount: Decimal? {
        input.amount
    }

    var amountBinding: Binding<String> {
        Binding(
            get: { self.input.amountString },
            set: { string in self.mutateInput { $0.setAmountString(string, context: self.inputContext) } }
        )
    }

    var fiatAmountBinding: Binding<String> {
        Binding(
            get: { self.input.fiatAmountString },
            set: { string in self.mutateInput { $0.setFiatAmountString(string, context: self.inputContext) } }
        )
    }

    /// The fraction-digit limit of the amount input
    var amountDecimals: Int {
        tokenOut?.decimals ?? AmountInputValidator.defaultMaxDecimals
    }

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

    var formState: CrossPayFormState {
        CrossPayFormState.resolve(
            isReachable: isReachable,
            hasReceiveToken: tokenOut != nil,
            hasAmount: amount != nil,
            hasAddress: resolvedAddress != nil,
            hasPayToken: tokenIn != nil,
            payWalletState: payWalletState,
            quote: quoteState,
            payBalance: payBalance,
            step: step,
            hasSendData: sendData != nil
        )
    }

    /// Fetches the provider catalog once, when the tab is first shown
    func syncAssetsIfRequired() {
        guard !assetsSyncRequested else {
            return
        }

        assetsSyncRequested = true
        service?.syncAssets()
    }

    func clearAmountIn() {
        mutateInput { $0.clear(context: inputContext) }
    }

    func set(address: ResolvedAddress?) {
        guard address != resolvedAddress else {
            return
        }

        resolvedAddress = address
        syncContactName()

        // A ZEC recipient narrows the usable routes, so a changed one re-quotes; other chains have one address kind.
        if tokenOut?.blockchainType == .zcash {
            scheduleQuote()
        }

        syncSendData()
    }

    /// The amount leaving the wallet is the quoted pay amount, not the typed amount in the receive token.
    func syncSpendStep() {
        guard case let .success(payAmount) = quoteState else {
            spendStep = nil
            return
        }

        spendStep = paySpendStepHandler?.step(amount: payAmount)
    }

    /// After a completed payment: the form empties, the tokens stay
    func reset() {
        resetAmountInput()
        set(address: nil)
        quoteTask?.cancel()
        quoteState = nil
    }
}

private extension CrossPayViewModel {
    var inputContext: AmountInputState.Context {
        let decimals = tokenOut?.decimals

        // Rounded DOWN to the receive token's precision: an over-precise value could never pass the strict
        // exactness check at preview.
        return .init(rate: coinPrice?.value, decimals: decimals, roundInput: { amount in
            guard let amount, let decimals else {
                return amount
            }

            return amount.roundedDown(decimal: decimals)
        })
    }

    var payWalletState: CrossPayFormState.PayWalletState {
        // a held wallet whose adapter is not ready has no handler and no balance yet: not synced, not a zero balance.
        // Not syncing either, as a wallet that never gets a handler would spin for ever
        if payWallet != nil, payHandler == nil {
            return .notSynced
        }

        guard payHandler != nil, let payAdapterState else {
            return .ready
        }

        if payAdapterState.syncing {
            return .syncing
        }

        return payAdapterState.isSynced ? .ready : .notSynced
    }

    var step: CrossPayFormState.Step? {
        switch spendStep {
        case let .required(title): return .required(title)
        case let .pending(title, _): return .pending(title)
        case .none: return nil
        }
    }

    /// Stores the new input; a changed amount re-quotes and re-syncs the send data
    func mutateInput(_ body: (inout AmountInputState) -> Void) {
        let oldAmount = input.amount
        var input = input
        body(&input)

        guard input != self.input else {
            return
        }

        self.input = input

        // the quote state written by `scheduleQuote()` re-syncs the send data
        if oldAmount != input.amount {
            scheduleQuote()
        }
    }

    func resetAmountInput() {
        mutateInput { $0.reset(context: inputContext) }
    }

    /// The first popular token CrossPay can deliver, without a context token: the product's base natives first.
    /// Falls back to the product's fallback token, else nil.
    func defaultTokenOut() -> Token? {
        let deliverable: (Token) -> Bool = { [service] token in
            guard CrossPayService.supportsRecipientChain(token.blockchainType) else {
                return false
            }

            guard let service, service.isCatalogLoaded else {
                return true
            }

            return service.supports(token: token)
        }

        if let token = MultiSwapPopularTokenResolver.tokens(for: nil).first(where: deliverable) {
            return token
        }

        guard let fallback = try? marketKit.token(query: ProductDefaults.current.swapFallbackTokenInQuery),
              CrossPayService.supportsRecipientChain(fallback.blockchainType)
        else {
            return nil
        }

        return fallback
    }

    /// The receive token preselected for a given pay token: its first popular counterpart CrossPay can deliver
    static func popularTokenOut(tokenIn: Token?) -> Token? {
        guard let tokenIn else {
            return nil
        }

        return MultiSwapPopularTokenResolver.tokens(for: tokenIn).first { CrossPayService.supportsRecipientChain($0.blockchainType) }
    }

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

    func syncContactName() {
        guard let tokenOut else {
            contactName = nil
            return
        }

        contactName = resolvedAddress.flatMap { contactManager.name(blockchainType: tokenOut.blockchainType, address: $0.address) }
    }

    /// Another currency is another rate: the token amount stays and a fiat amount typed in the old currency gives way
    /// to the token amount's value in the new one. A new rate in the same currency goes through `coinPrice` alone.
    func handle(currency: Currency) {
        let codeChanged = currency.code != self.currency.code

        self.currency = currency
        subscribeCoinPrice(token: tokenOut)

        if codeChanged {
            mutateInput { $0.currencyChanged(context: inputContext) }
        }
    }

    /// Back online: what waited for the network is asked again, once per reconnection. The catalog only when the tab
    /// already asked for it (it is fetched once the tab is shown), the quote only when it is pending or failed on the
    /// network
    func handle(isReachable: Bool) {
        let regained = isReachable && !self.isReachable
        self.isReachable = isReachable

        guard regained else {
            return
        }

        if assetsSyncRequested, let service, !service.isCatalogLoaded {
            service.syncAssets()
        }

        switch quoteState {
        case .loading, .error(.networkError): scheduleQuote()
        default: ()
        }
    }

    func syncAvailable() {
        let isAvailable = service != nil && AppStateManager.instance.swapEnabled

        guard isAvailable != self.isAvailable else {
            return
        }

        self.isAvailable = isAvailable
        scheduleQuote()
    }

    func onAssetsSync() {
        if resolvesDefaultTokenOut, tokenOut == nil, let token = defaultTokenOut() {
            selectedTokenOut = token
        }

        // nil too: a token selected before the asset map landed is checked now; an "unsupported" read before the
        // catalog was complete is re-checked against the loaded one, and so is a "no route": before the provider
        // list syncs no venue has an execution type, so every route is dropped
        if quoteState == .loading || quoteState == nil || quoteState == .error(.tokenUnsupported) || quoteState == .error(.noRoute) {
            scheduleQuote()
        }
    }

    func handle(walletData: WalletManager.WalletData) {
        let accountChanged = walletData.account?.id != currentAccountId
        currentAccountId = walletData.account?.id

        if accountChanged {
            // a recipient entered for the previous account must not carry over to the new one
            set(address: nil)
            accountChangedSubject.send()
        }

        guard let tokenIn else {
            return
        }

        let payWalletGone = payWallet.map { wallet in !walletData.wallets.contains(wallet) } ?? false
        // a pay token the user enabled after choosing it
        let payWalletAdded = payWallet == nil && Self.wallet(token: tokenIn, wallets: walletData.wallets) != nil

        if accountChanged || payWalletGone || payWalletAdded {
            rebindPayWallet(token: tokenIn, wallets: walletData.wallets)
        }
    }

    /// A pay wallet whose adapter was not ready yet, or was rebuilt, gets a handler for the current adapter now
    func onAdaptersReady() {
        let wallets = walletManager.activeWallets

        guard let tokenIn, let wallet = payWallet ?? Self.wallet(token: tokenIn, wallets: wallets),
              payWallet == nil || adapter(wallet: wallet) !== payAdapter
        else {
            return
        }

        rebindPayWallet(token: tokenIn, wallets: wallets)
    }

    /// Binds again and re-quotes only when the binding changed and has a handler, so a wallet still without one does
    /// not flicker through a new quote
    func rebindPayWallet(token: Token, wallets: [Wallet]) {
        let oldWallet = payWallet
        let oldAdapter = payAdapter

        bindPayWallet(token: token, wallets: wallets)

        guard payWallet != oldWallet || payAdapter !== oldAdapter else {
            return
        }

        if payHandler != nil || payWallet == nil {
            requote()
        }
    }

    /// held weakly: a freed adapter reads as nil and is never mistaken for a new one
    func adapter(wallet: Wallet) -> AnyObject? {
        adapterManager.adapter(for: wallet).map { $0 as AnyObject }
    }

    static func wallet(token: Token, wallets: [Wallet]) -> Wallet? {
        wallets.first { $0.token == token }
            ?? wallets.first { $0.token.coin.uid == token.coin.uid && $0.token.blockchainType == token.blockchainType }
    }

    /// The quote state written by `scheduleQuote()` re-syncs the send data
    func requote() {
        quoteTask?.cancel()
        quoteState = nil
        scheduleQuote()
    }

    func onSelect(tokenOut token: Token) {
        guard tokenOut != token else {
            return
        }

        tokenOut = token

        quoteTask?.cancel()
        quoteState = nil

        // The amount belongs to the previous token, and the recipient was checked for it (the address risk check is
        // per token): neither is carried over.
        resetAmountInput()
        set(address: nil)

        subscribeCoinPrice(token: token)
        // the cleared amount does not re-quote when it was already empty
        scheduleQuote()
    }

    /// The amount and the recipient are in the receive token, so they stay
    func onSelect(tokenIn token: Token) {
        guard tokenIn != token else {
            return
        }

        bindPayWallet(token: token, wallets: walletManager.activeWallets)
        requote()
    }

    /// The pay wallet is the active wallet of the token, else of the same coin on the same chain; a token the
    /// user does not hold has no wallet, a zero balance and no handler
    func bindPayWallet(token: Token, wallets: [Wallet]) {
        payCancellables = Set()

        let wallet = Self.wallet(token: token, wallets: wallets)

        payWallet = wallet
        payAdapter = wallet.flatMap { adapter(wallet: $0) }
        tokenIn = wallet?.token ?? token
        payHandler = wallet.flatMap { SendHandlerFactory.preSendHandler(wallet: $0, address: nil) }
        paySpendStepHandler = wallet.flatMap { SpendStepHandlerFactory.handler(wallet: $0, purpose: .send) }

        if let payHandler {
            payBalance = payHandler.balance
            payAdapterState = payHandler.state

            payHandler.balancePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in
                    self?.payBalance = $0
                    self?.syncSendData()
                }
                .store(in: &payCancellables)

            payHandler.statePublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.payAdapterState = $0 }
                .store(in: &payCancellables)
        } else {
            // a token the user does not hold has a zero balance; a held one without a handler has none known yet
            payBalance = wallet == nil ? 0 : nil
            payAdapterState = nil
        }

        paySpendStepHandler?.updatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncSpendStep() }
            .store(in: &payCancellables)

        // every binding change re-syncs: a request built from the previous handler must not survive a rebind that
        // does not re-quote
        syncSpendStep()
        syncSendData()
    }

    func syncSendData() {
        // a held pay wallet without a handler has no balance known yet: nothing is sent from it until it has one
        guard isAvailable, let tokenIn, let tokenOut, let amount, amount > 0, let resolvedAddress,
              case let .success(payAmount) = quoteState, payWallet == nil || payHandler != nil
        else {
            sendData = nil
            return
        }

        if let payBalance, payAmount > payBalance {
            sendData = nil
            return
        }

        let request = CrossPayRequest(
            tokenIn: tokenIn,
            tokenOut: tokenOut,
            recipient: resolvedAddress.address,
            amount: amount,
            depositSettings: payHandler?.depositSettingsSnapshot
        )

        // the recipient, saved to the recent addresses under the receive token's chain after the send
        sendData = .init(sendData: .crossPay(request: request), address: resolvedAddress.address)
    }

    func scheduleQuote() {
        quoteTask?.cancel()

        guard isAvailable, let tokenOut else {
            quoteState = nil
            return
        }

        // The receive side is known without a pay token. Only once the asset map has landed: before that every
        // token would read unsupported.
        if !CrossPayService.supportsRecipientChain(tokenOut.blockchainType) {
            quoteState = .error(.tokenUnsupported)
            return
        }

        if let service, service.isCatalogLoaded, !service.supports(token: tokenOut) {
            quoteState = .error(.tokenUnsupported)
            return
        }

        guard let tokenIn else {
            quoteState = nil
            return
        }

        if PrivateSendHandlerProvider.baseToken(token: tokenIn) == nil || tokenIn == tokenOut {
            quoteState = .error(.tokenUnsupported)
            return
        }

        // A pair the provider cannot route is known without an amount, so it shows on selecting the token.
        if let service, service.isCatalogLoaded, !service.supports(tokenIn: tokenIn, tokenOut: tokenOut) {
            quoteState = .error(.tokenUnsupported)
            return
        }

        guard let amount, amount > 0 else {
            quoteState = nil
            return
        }

        guard let service else {
            quoteState = .error(.tokenUnsupported)
            return
        }

        // A ZEC recipient decides which routes are usable, so it is part of a ZEC quote. Other chains have one
        // address kind and do not re-quote on an address change, so their recipient stays out of it.
        let recipient = tokenOut.blockchainType == .zcash ? resolvedAddress?.address : nil

        quoteState = .loading

        quoteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.quoteDebounce * 1_000_000_000))
            guard !Task.isCancelled else { return }

            // Catalog not landed yet: re-kick the sync (deduped and expiration-guarded in the catalog, so a failed
            // fetch gets retried) and stay in Loading until it publishes.
            guard service.isCatalogLoaded else {
                service.syncAssets()
                return
            }

            let state: CrossPayQuoteState

            if !service.supports(tokenIn: tokenIn, tokenOut: tokenOut) {
                state = .error(.tokenUnsupported)
            } else {
                do {
                    let payAmount = try await service.quote(tokenIn: tokenIn, tokenOut: tokenOut, amountOut: amount, recipient: recipient)
                    state = .success(payAmount: payAmount)
                } catch let error as CrossPayError {
                    state = .error(error)
                } catch {
                    state = .error(.networkError(error))
                }
            }

            guard !Task.isCancelled else { return }

            await MainActor.run { [weak self] in
                // A token, the amount or the ZEC recipient changed while quoting: this result is stale.
                guard !Task.isCancelled, let self, self.tokenIn == tokenIn, self.tokenOut == tokenOut, self.amount == amount,
                      (tokenOut.blockchainType == .zcash ? resolvedAddress?.address : nil) == recipient
                else {
                    return
                }

                quoteState = state
            }
        }
    }
}
