import Combine
import Foundation
import HsExtensions
import MarketKit
import RxSwift

public class MultiSwapViewModel: ObservableObject {
    private let autoRefreshDuration: Double = 20

    private var cancellables = Set<AnyCancellable>()
    private var disposeBag = DisposeBag()
    private var providerCancellables = Set<AnyCancellable>()
    private var quotesTask: AnyTask?
    private var swapTask: AnyTask?
    private var defaultTokensTask: AnyTask?
    private var rateInCancellable: AnyCancellable?
    private var rateOutCancellable: AnyCancellable?
    private var timer: Timer?
    private var autoQuotingEnabled = true
    private var quotesInterrupted = false

    private var balanceDisposeBag = DisposeBag()

    // the sell wallet's step before spending, such as shielding transparent ZEC: per wallet, like the balance adapter
    private(set) var spendStepHandler: ISpendStepHandler?
    private var spendStepCancellable: AnyCancellable?

    private var providers: [IMultiSwapProvider] = []
    let swapProviderManager = Core.shared.swapProviderManager
    private let currencyManager = Core.shared.currencyManager
    private let marketKit = Core.shared.marketKit
    private let accountManager = Core.shared.accountManager
    private let walletManager = Core.shared.walletManager
    private let adapterManager = Core.shared.adapterManager
    private let localStorage = Core.shared.localStorage
    private let pathFinder = SwapPathFinder.make()
    private let restoreSettingsService: RestoreSettingsService
    private let restoreSettingsView: RestoreSettingsView

    @Published var currency: Currency

    private let hasExplicitToken: Bool
    private let autoResolveTokenOut: Bool
    private let customDecimals: Int?
    private var tokensManuallySet = false
    private var currentAccountId: String?
    private var defaultTokensCancellable: AnyCancellable?

    private var enteringFiat = false

    /// External delivery address entered before confirmation for a tokenOut the account
    /// can't hold. Shared with the confirmation handler, which writes back into it when the
    /// user edits the recipient there. Cleared whenever tokenOut changes or the account
    /// switches, and when tokenIn changes while the address is optional, so it can only ever
    /// hold an address meant for the current pair.
    let externalRecipientHolder = SwapExternalRecipientHolder()

    var externalRecipient: String? {
        // Only honored while the address is actually required: a recipient set on the
        // confirmation screen of an ordinary swap stays local to that confirmation, as before.
        externalRecipientRequired ? externalRecipientHolder.address : nil
    }

    func setExternalRecipient(address: String) {
        externalRecipientHolder.address = address
    }

    /// tokenOut the account can't hold: the swap is deliverable only to an external
    /// address, which the user is asked for before the confirmation screen
    var externalRecipientRequired: Bool {
        externalRecipientRequired(tokenOut: internalTokenOut)
    }

    private func externalRecipientRequired(tokenOut: Token?) -> Bool {
        guard let tokenOut, let accountType = accountManager.activeAccount?.type else {
            return false
        }

        return !accountType.supports(token: tokenOut)
    }

    @Published public var validProviders = [IMultiSwapProvider]()

    /// A 1-hop route offered when the pair can't be served directly: no provider supports it, or
    /// the ones that do came back with no quotes. It is never quoted itself.
    @Published public private(set) var suggestedPath: SwapPath?

    /// The (pair, valid providers) of the last quote round that finished with zero quotes
    private var emptyRoundKey: QuoteRoundKey?

    private var internalTokenIn: Token? {
        didSet {
            guard internalTokenIn != oldValue else {
                return
            }

            // An optional recipient set on the confirmation screen may not suit the new sell
            // chain (a unified ZEC address does not fit a UTXO route memo), and would otherwise
            // be picked up as the next confirmation's initial recipient. A required one stays:
            // an account that cannot hold ZEC sells from one chain family only, so its sell
            // chain never moves between a UTXO route and a memo-capable one.
            if !externalRecipientRequired {
                externalRecipientHolder.address = nil
            }

            syncValidProviders()

            if internalTokenIn != tokenIn {
                tokenIn = internalTokenIn
            }

            if let internalTokenIn {
                coinPriceIn = marketKit.freshCoinPrice(coinUid: internalTokenIn.coin.uid, currencyCode: currency.code)
                rateInCancellable = marketKit.freshCoinPricePublisher(coinUid: internalTokenIn.coin.uid, currencyCode: currency.code)
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] price in self?.coinPriceIn = price }
            } else {
                coinPriceIn = nil
                rateInCancellable = nil
            }

            syncAdapter()
        }
    }

    @Published public var tokenIn: Token? {
        didSet {
            guard internalTokenIn != tokenIn else {
                return
            }

            tokensManuallySet = true

            if enteringFiat {
                fiatAmountIn = nil
            } else {
                amountIn = nil
            }

            let oldTokenIn = internalTokenIn

            internalTokenIn = tokenIn

            if internalTokenOut == tokenIn {
                internalTokenOut = oldTokenIn
            }

            priceFlipped = false
            internalUserSelectedQuoteId = nil

            syncQuotes()
        }
    }

    private var internalTokenOut: Token? {
        didSet {
            guard internalTokenOut != oldValue else {
                return
            }

            // An address entered for the previous tokenOut is meaningless for the new one —
            // and would otherwise be picked up as the confirmation's initial recipient.
            externalRecipientHolder.address = nil

            syncValidProviders()

            if internalTokenOut != tokenOut {
                tokenOut = internalTokenOut
            }

            if let internalTokenOut {
                rateOut = marketKit.freshCoinPrice(coinUid: internalTokenOut.coin.uid, currencyCode: currency.code)?.value
                rateOutCancellable = marketKit.freshCoinPricePublisher(coinUid: internalTokenOut.coin.uid, currencyCode: currency.code)
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] price in self?.rateOut = price.value }
            } else {
                rateOut = nil
                rateOutCancellable = nil
            }
        }
    }

    @Published public var tokenOut: Token? {
        didSet {
            guard internalTokenOut != tokenOut else {
                return
            }

            // picking the current sell token on the You Get side swaps the pair — blocked
            // when the current tokenOut needs external delivery (same rule as the switch
            // arrow), else an externally-delivered token would become the unsignable sell side
            if internalTokenIn == tokenOut, externalRecipientRequired(tokenOut: internalTokenOut) {
                tokenOut = internalTokenOut
                return
            }

            tokensManuallySet = true

            let oldTokenOut = internalTokenOut

            internalTokenOut = tokenOut

            if internalTokenIn == tokenOut {
                amountIn = nil
                internalTokenIn = oldTokenOut
            }

            priceFlipped = false
            internalUserSelectedQuoteId = nil

            syncQuotes()
        }
    }

    @Published public var adapterState: AdapterState?
    @Published public var availableBalance: Decimal?

    /// the sell token has an active wallet; its adapter is created asynchronously after the wallet is saved
    @Published private var tokenInWalletActive = false

    @Published var spendStep: SpendStep?

    var spendMode: BalanceAdapterSpendMode

    @Published var coinPriceIn: CoinPrice? {
        didSet {
            // the rate is gone while the fiat amount is typed: switch to the token amount and keep its last value;
            // the sync below then empties the fiat amount without touching the token amount
            if coinPriceIn == nil, enteringFiat {
                enteringFiat = false
            }

            syncFiatAmountIn()

            // a lone decimal separator parses to nil, so the sync leaves it behind: no rate, no fiat text.
            // `fiatAmountIn` is nil here, so the string's `didSet` stops at its guard. The token field is left alone.
            if coinPriceIn == nil, !fiatAmountString.isEmpty {
                fiatAmountString = ""
            }
        }
    }

    @Published var rateOut: Decimal? {
        didSet {
            syncFiatAmountOut()
        }
    }

    /// The fraction-digit limit of the "You pay" amount input.
    var amountInDecimals: Int {
        tokenIn?.decimals ?? AmountInputValidator.defaultMaxDecimals
    }

    public var amountIn: Decimal? {
        didSet {
            internalUserSelectedQuoteId = nil

            syncQuotes()
            syncFiatAmountIn()
            syncSpendStep()

            let amount = AmountDecimalParser.parseAnyDecimal(from: amountString)

            if amount != amountIn {
                amountString = AmountDecimalParser.string(from: amountIn)
            }
        }
    }

    @Published public var amountString: String = "" {
        didSet {
            let amount = AmountDecimalParser.parseAnyDecimal(from: amountString)

            guard amount != amountIn else {
                return
            }

            enteringFiat = false

            amountIn = amount
        }
    }

    @Published var fiatAmountIn: Decimal? {
        didSet {
            syncAmountIn()

            let amount = AmountDecimalParser.parseAnyDecimal(from: fiatAmountString)?.rounded(decimal: 2)

            if amount != fiatAmountIn {
                fiatAmountString = AmountDecimalParser.string(from: fiatAmountIn)
            }
        }
    }

    @Published var fiatAmountString: String = "" {
        didSet {
            let amount = AmountDecimalParser.parseAnyDecimal(from: fiatAmountString)?.rounded(decimal: 2)

            guard amount != fiatAmountIn else {
                return
            }

            enteringFiat = true

            fiatAmountIn = amount
        }
    }

    @Published public var currentQuote: Quote? {
        didSet {
            // Quotes can be more precise than tokenOut allows; never show more than will be received
            amountOut = currentQuote.map { quote in
                internalTokenOut.map { quote.quote.expectedBuyAmount.roundedDown(decimal: $0.decimals) } ?? quote.quote.expectedBuyAmount
            }
            syncFiatAmountOut()
            syncPrice()
        }
    }

    @Published var bestQuote: Quote?

    /// The quote the confirmation was opened for: the one the AML precheck validated, set by the view
    /// right before presenting the send screen, which reads it instead of `currentQuote`.
    var confirmationQuote: Quote?

    private var internalUserSelectedQuoteId: String? {
        didSet {
            guard internalUserSelectedQuoteId != oldValue else {
                return
            }

            if internalUserSelectedQuoteId != userSelectedQuoteId {
                userSelectedQuoteId = internalUserSelectedQuoteId
            }
        }
    }

    /// The `Quote.key` the user picked on the quotes sheet; cleared when the pair or the amount changes.
    /// A key no longer quoted after a refresh falls back to the best quote.
    @Published public var userSelectedQuoteId: String? {
        didSet {
            guard userSelectedQuoteId != internalUserSelectedQuoteId else {
                return
            }

            internalUserSelectedQuoteId = userSelectedQuoteId
            syncCurrentQuote()
        }
    }

    @Published var quotes: [Quote] = [] {
        didSet {
            bestQuote = MultiSwapQuoteSelector.best(quotes)

            syncCurrentQuote()

            timer?.invalidate()
            nextQuoteTime = nil

            if !quotes.isEmpty {
                nextQuoteTime = Date().timeIntervalSince1970 + autoRefreshDuration

                if autoQuotingEnabled {
                    timer = Timer.scheduledTimer(withTimeInterval: autoRefreshDuration, repeats: false) { [weak self] _ in
                        self?.syncQuotes(silent: true)
                    }
                }
            }

            didUpdateQuotes()
        }
    }

    @Published public var amountOut: Decimal?
    @Published var fiatAmountOut: Decimal? {
        didSet {
            syncPriceImpact()
        }
    }

    @Published var price: String?
    private var priceFlipped = false

    @Published public var quoting = false
    @Published public var validatingProvider = false
    private var validationTask: Task<Void, Never>?
    private var validationId: UUID?
    private var nextQuoteTime: Double?

    @Published var priceImpact: Decimal?

    @Published var quoteSortType: QuoteSortType = .bestRate

    public init(token: Token? = nil, tokenOut: Token? = nil, autoResolveTokenOut: Bool = true, customDecimals: Int? = nil) {
        currency = currencyManager.baseCurrency
        spendMode = .fromBalanceState
        hasExplicitToken = token != nil || tokenOut != nil
        self.autoResolveTokenOut = autoResolveTokenOut
        self.customDecimals = customDecimals
        currentAccountId = accountManager.activeAccount?.id
        (restoreSettingsService, restoreSettingsView) = RestoreSettingsModule.module(statPage: .swap)
        providers = resolveProviders()

        defer {
            if token != nil || tokenOut != nil {
                internalTokenIn = token
                internalTokenOut = tokenOut
                syncDefaultTokens()
            } else {
                scheduleDefaultTokensSync()
            }
        }

        currencyManager.$baseCurrency
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.currency = $0 }
            .store(in: &cancellables)

        // Fires on EVERY applied provider list — `@PostPublished` is a plain PassthroughSubject with
        // no equality check. Venue names, AML badges and the split tab's availability all come from
        // that list, so a sync re-resolves the providers and re-quotes (which re-decorates the quotes).
        swapProviderManager.$syncVersion
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else {
                    return
                }

                providers = resolveProviders()
                syncValidProviders()
                syncQuotesOnProvidersChange()
                subscribeToProviders()
            }
            .store(in: &cancellables)

        walletManager.activeWalletDataUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] walletData in
                self?.handle(walletData: walletData)
            }
            .store(in: &cancellables)

        adapterManager.adapterDataReadyPublisher
            // off the sender's serial queue: syncAdapter re-enters adapterManager.queue.sync
            // (the Rx subscribe helper hopped via observeOn(Concurrent...) — keep that semantic)
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self] _ in
                self?.syncAdapter()
            }
            .store(in: &cancellables)

        restoreSettingsService.approveSettingsPublisher
            .receive(on: DispatchQueue.global(qos: .userInitiated))
            .sink { [weak self] tokenWithSettings in
                self?.handleApproveRestoreSettings(token: tokenWithSettings.token, settings: tokenWithSettings.settings)
            }
            .store(in: &cancellables)

        subscribeToProviders()

        syncFiatAmountIn()
        syncFiatAmountOut()

        swapProviderManager.sync()
        startSession()
    }

    /// A fresh `X-Session-Id` for the quotes about to be compared: on open and after a completed swap.
    func startSession() {
        for provider in providers {
            provider.startSession()
        }
    }

    /// account switched -> full re-resolve; enabled source disappeared (spec rule 1.3) -> re-resolve
    private func handle(walletData: WalletManager.WalletData) {
        let accountChanged = walletData.account?.id != currentAccountId
        currentAccountId = walletData.account?.id

        tokenInWalletActive = internalTokenIn.map { token in walletData.wallets.contains { $0.token == token } } ?? false

        if accountChanged {
            // an external recipient entered for the previous account must not silently
            // redirect the new account's swaps, even if the pair stays the same — also
            // with an explicit token, where no default-pair re-resolve happens below
            externalRecipientHolder.address = nil
        }

        guard !hasExplicitToken else {
            return
        }

        if accountChanged {
            tokensManuallySet = false
            scheduleDefaultTokensSync()
            return
        }

        if !tokensManuallySet, let internalTokenIn, !walletData.wallets.contains(where: { $0.token == internalTokenIn }) {
            scheduleDefaultTokensSync()
        }
    }

    // one-shot: resolve now if adapters are ready or there is nothing to wait for, otherwise once on ready
    private func scheduleDefaultTokensSync() {
        defaultTokensCancellable = nil

        let wallets = walletManager.activeWallets
        let resolvesImmediately = wallets.isEmpty || wallets.contains { adapterManager.balanceAdapter(for: $0) != nil }

        if resolvesImmediately {
            syncDefaultTokens()
            return
        }

        defaultTokensCancellable = adapterManager.adapterDataReadyPublisher
            .prefix(1)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncDefaultTokens()
            }
    }

    private func syncDefaultTokens() {
        guard !tokensManuallySet else {
            return
        }

        if hasExplicitToken {
            guard autoResolveTokenOut, internalTokenIn == nil || internalTokenOut == nil else {
                return
            }
        }

        let explicitToken = hasExplicitToken ? internalTokenIn : nil
        let explicitTokenOut = hasExplicitToken ? internalTokenOut : nil
        let currencyCode = currency.code

        defaultTokensTask = Task { [weak self] in
            guard let self else {
                return
            }

            let productDefaults = ProductDefaults.current
            let fallbackIn = try? marketKit.token(query: productDefaults.swapFallbackTokenInQuery)
            let fallbackOut = try? marketKit.token(query: productDefaults.swapFallbackTokenOutQuery)

            let wallets = walletManager.activeWallets
            let coinPriceMap = marketKit.coinPriceMap(coinUids: wallets.map(\.coin.uid).removeDuplicates(), currencyCode: currencyCode)

            let items = wallets.map { wallet in
                MultiSwapDefaultPairResolver.Item(
                    token: wallet.token,
                    balance: adapterManager.balanceAdapter(for: wallet)?.balanceData.available ?? 0,
                    price: coinPriceMap[wallet.coin.uid]?.value
                )
            }

            let pair = MultiSwapDefaultPairResolver.resolve(
                .init(
                    explicitToken: explicitToken,
                    explicitTokenOut: explicitTokenOut,
                    autoResolveTokenOut: autoResolveTokenOut,
                    hasWallets: accountManager.activeAccount != nil && !wallets.isEmpty,
                    items: items,
                    popularTokens: { [marketKit] in MultiSwapPopularTokenResolver.tokens(marketKit: marketKit, for: $0) },
                    fallbackIn: fallbackIn,
                    fallbackOut: fallbackOut,
                    fallbackInBlockchainType: productDefaults.swapFallbackTokenInQuery.blockchainType
                )
            )

            guard !Task.isCancelled else {
                return
            }

            await apply(tokenIn: pair.tokenIn, tokenOut: pair.tokenOut)
        }
        .erased()
    }

    @MainActor private func apply(tokenIn: Token?, tokenOut: Token?) {
        guard !tokensManuallySet else {
            return
        }

        if hasExplicitToken {
            if internalTokenOut == nil, let tokenOut {
                internalTokenOut = activeWalletToken(for: tokenOut)
            }

            if internalTokenIn == nil, let tokenIn {
                let token = activeWalletToken(for: tokenIn)

                // An amount typed while there was no sell token may be more precise than the token allows.
                // Rounded before the token is set, so the quote triggered by the token uses the rounded amount.
                if let amountIn, amountIn.roundedDown(decimal: token.decimals) != amountIn {
                    self.amountIn = amountIn.roundedDown(decimal: token.decimals)
                }

                internalTokenIn = token
            }

            return
        }

        set(
            tokenIn: tokenIn.map { activeWalletToken(for: $0) },
            tokenOut: tokenOut.map { activeWalletToken(for: $0) }
        )
    }

    private func set(tokenIn: Token?, tokenOut: Token?) {
        guard tokenIn != internalTokenIn || tokenOut != internalTokenOut else {
            return
        }

        internalTokenIn = tokenIn
        internalTokenOut = tokenOut

        priceFlipped = false
        internalUserSelectedQuoteId = nil

        if enteringFiat {
            fiatAmountIn = nil
        } else {
            amountIn = nil
        }
    }

    private func activeWalletToken(for token: Token) -> Token {
        walletManager.activeWallets.first { $0.token.coin.uid == token.coin.uid && $0.token.blockchainType == token.blockchainType }?.token ?? token
    }

    private func syncAdapter() {
        balanceDisposeBag = .init()

        let walletActive = internalTokenIn.map { token in walletManager.activeWallets.contains { $0.token == token } } ?? false

        if let internalTokenIn,
           let wallet = walletManager.activeWallets.first(where: { $0.token == internalTokenIn }),
           let adapter = adapterManager.balanceAdapter(for: wallet)
        {
            let balanceState = adapter.balanceState
            let balance = adapter.balanceData.available
            let mode = adapter.spendMode
            let spendStepHandler = SpendStepHandlerFactory.handler(wallet: wallet, purpose: .swap)

            DispatchQueue.main.async { [weak self] in
                self?.tokenInWalletActive = walletActive
                self?.adapterState = balanceState
                self?.availableBalance = balance
                self?.spendMode = mode
                self?.set(spendStepHandler: spendStepHandler)
            }

            adapter.balanceStateUpdatedObservable
                .subscribeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
                .observeOn(MainScheduler.instance)
                .subscribe { [weak self, weak adapter] state in
                    self?.adapterState = state
                    self?.spendMode = adapter?.spendMode ?? .fromBalanceState
                }
                .disposed(by: balanceDisposeBag)

            adapter.balanceDataUpdatedObservable
                .subscribeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
                .observeOn(MainScheduler.instance)
                .subscribe { [weak self] balanceData in
                    self?.availableBalance = balanceData.available
                }
                .disposed(by: balanceDisposeBag)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.tokenInWalletActive = walletActive
                self?.adapterState = nil
                self?.availableBalance = nil
                self?.spendMode = .fromBalanceState
                self?.set(spendStepHandler: nil)
            }
        }
    }

    private func set(spendStepHandler: ISpendStepHandler?) {
        self.spendStepHandler = spendStepHandler

        spendStepCancellable = spendStepHandler?.updatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncSpendStep() }

        syncSpendStep()
    }

    func syncSpendStep() {
        spendStep = amountIn.flatMap { spendStepHandler?.step(amount: $0) }
    }

    func subscribeToProviders() {
        providerCancellables = Set<AnyCancellable>()

        for provider in providers {
            if let syncPublisher = provider.syncPublisher {
                syncPublisher
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] in
                        self?.syncValidProviders()
                        self?.syncQuotesOnProvidersChange()
                    }
                    .store(in: &providerCancellables)
            }
        }
    }

    // While auto quoting is stopped (hidden tab, presented sheet) a provider change must not start a
    // round: it is deferred to `autoQuoteIfRequired`, which requotes an interrupted round on resume
    private func syncQuotesOnProvidersChange() {
        guard autoQuotingEnabled else {
            quotesTask = nil
            quotesInterrupted = true

            if quoting {
                quoting = false
            }

            return
        }

        syncQuotes(silent: true)
    }

    /// The backend answers only with routes that can serve the pair, so every provider is asked once
    /// both tokens are set; a pair no venue serves simply yields no quotes.
    private func syncValidProviders() {
        if internalTokenIn != nil, internalTokenOut != nil {
            validProviders = providers
        } else {
            validProviders = []
        }

        syncSuggestedPath()
    }

    private var currentRoundKey: QuoteRoundKey? {
        guard let internalTokenIn, let internalTokenOut, !validProviders.isEmpty else {
            return nil
        }

        return QuoteRoundKey(tokenIn: internalTokenIn, tokenOut: internalTokenOut, providerIds: Set(validProviders.map(\.id)))
    }

    /// Scoped to the pair and its valid providers: a changed pair or an untried set of providers
    /// has not failed at anything yet. The amount is deliberately not part of it, so the
    /// suggestion stays put while the user edits the amount and leaves only once quotes arrive.
    private var quotesUnavailable: Bool {
        emptyRoundKey != nil && emptyRoundKey == currentRoundKey
    }

    private func syncSuggestedPath() {
        var path: SwapPath?

        if suggestedPathEnabled, let internalTokenIn, let internalTokenOut, validProviders.isEmpty || quotesUnavailable {
            let catalog = Core.shared.swapAssetCatalog

            path = pathFinder.find(
                tokenIn: internalTokenIn,
                tokenOut: internalTokenOut,
                isKnown: { catalog.contains(token: $0) }
            )
        }

        if suggestedPath != path {
            suggestedPath = path
        }
    }

    private func syncCurrentQuote() {
        currentQuote = MultiSwapQuoteSelector.current(quotes: quotes, userSelectedKey: internalUserSelectedQuoteId, best: bestQuote)
    }

    private func syncAmountIn() {
        guard enteringFiat else {
            return
        }

        guard let coinPriceIn, let fiatAmountIn, let tokenIn else {
            amountIn = nil
            return
        }

        amountIn = (fiatAmountIn / coinPriceIn.value).roundedDown(decimal: customDecimals ?? tokenIn.decimals)
    }

    private func syncFiatAmountIn() {
        guard !enteringFiat else {
            return
        }

        guard let coinPriceIn, let amountIn else {
            fiatAmountIn = nil
            return
        }

        fiatAmountIn = (amountIn * coinPriceIn.value).rounded(decimal: 2)
    }

    private func syncFiatAmountOut() {
        guard let rateOut, let amountOut else {
            fiatAmountOut = nil
            return
        }

        fiatAmountOut = (amountOut * rateOut).rounded(decimal: 2)
    }

    func syncPriceImpact() {
        guard let fiatAmountIn, let fiatAmountOut, fiatAmountIn != 0, fiatAmountIn > fiatAmountOut else {
            priceImpact = nil
            return
        }

        priceImpact = (fiatAmountOut * 100 / fiatAmountIn) - 100
    }

    func syncQuotes(silent: Bool = false) {
        quotesTask = nil
        quotesInterrupted = false

        if !silent {
            quotes = []
        }

        guard let internalTokenIn, let internalTokenOut, let amountIn, amountIn != 0, !validProviders.isEmpty else {
            if quoting {
                quoting = false
            }

            return
        }

        if !quoting, !silent {
            quoting = true
        }

        let roundKey = currentRoundKey
        let fetchQuote = quoteFetcher()

        quotesTask = Task { [weak self, validProviders] in
            let providerQuotes: [[Quote]] = await withTaskGroup(of: [Quote].self) { group in
                for provider in validProviders {
                    group.addTask {
                        do {
                            let quoteTask = Task {
                                try await fetchQuote(provider, internalTokenIn, internalTokenOut, amountIn)
                            }

                            // Per-provider quote timeout. One `/v3/rate` fans out to every venue, so it
                            // must exceed uswap-server's own budget (12s per provider / 15s overall)
                            // or slow-but-valid cross-chain aggregators get cancelled mid-quote.
                            let timeoutTask = Task {
                                try await Task.sleep(seconds: Self.quoteTimeout)
                                quoteTask.cancel()
                            }

                            return try await withTaskCancellationHandler {
                                let quotes = try await quoteTask.value
                                timeoutTask.cancel()

                                return quotes.map { Quote(provider: provider, quote: $0) }
                            } onCancel: {
                                quoteTask.cancel()
                                timeoutTask.cancel()
                            }
                        } catch {
                            print("QUOTE ERROR: \(provider.id): \(error)")
                            return []
                        }
                    }
                }

                var quotes = [[Quote]]()

                for await providerQuotes in group {
                    quotes.append(providerQuotes)
                }

                return quotes
            }

            let quotes = MultiSwapQuoteSelector.sorted(MultiSwapQuoteSelector.dedupe(providerQuotes.flatMap { $0 }), by: .bestRate)
            let decorated = Self.decorated(quotes: quotes)

            if !Task.isCancelled {
                await MainActor.run { [weak self, decorated] in
                    guard let self, !Task.isCancelled else {
                        return
                    }

                    quotesTask = nil
                    quoting = false
                    self.quotes = decorated

                    let wasUnavailable = quotesUnavailable
                    emptyRoundKey = decorated.isEmpty ? roundKey : nil

                    if quotesUnavailable != wasUnavailable {
                        syncSuggestedPath()
                    }
                }
            }
        }
        .erased()
    }

    // MARK: Subclass hooks (SplitSwapViewModel)

    typealias QuoteFetcher = (IMultiSwapProvider, Token, Token, Decimal) async throws -> [MultiSwapQuote]

    /// Called at the end of every `quotes` assignment, after the dependent state is synced
    func didUpdateQuotes() {}

    /// Providers this view model quotes. Called from init and on every provider list sync, so an
    /// override must not rely on state set after `super.init`.
    func resolveProviders() -> [IMultiSwapProvider] {
        SwapProviderFactory.providers
    }

    /// The per-provider quote call of a quote round (one call, every route). Built once per round on
    /// the main thread, so an override can snapshot its own inputs; the closure runs off the main
    /// thread and must not capture the view model.
    func quoteFetcher() -> QuoteFetcher {
        { provider, tokenIn, tokenOut, amountIn in
            try await provider.quotes(tokenIn: tokenIn, tokenOut: tokenOut, amountIn: amountIn)
        }
    }

    var suggestedPathEnabled: Bool {
        true
    }

    /// After a completed swap: the next quotes belong to a new session.
    public func reset() {
        amountIn = nil
        startSession()
    }

    private func syncPrice() {
        if let tokenIn, let tokenOut, let amountIn, amountIn != 0, let amountOut = currentQuote?.quote.expectedBuyAmount {
            var showAsIn = amountIn < amountOut

            if priceFlipped {
                showAsIn.toggle()
            }

            let tokenA = showAsIn ? tokenIn : tokenOut
            let tokenB = showAsIn ? tokenOut : tokenIn
            let amountA = showAsIn ? amountIn : amountOut
            let amountB = showAsIn ? amountOut : amountIn

            let formattedValue = ValueFormatter.instance.formatShort(value: amountB / amountA, decimalCount: tokenB.decimals)
            price = formattedValue.map { "1 \(tokenA.coin.code) = \($0) \(tokenB.coin.code)" }
        } else {
            price = nil
        }
    }
}

public extension MultiSwapViewModel {
    func interchange() {
        // an externally-delivered tokenOut can't become the sell side — the account
        // can't sign transactions for it
        guard !externalRecipientRequired else {
            return
        }

        tokensManuallySet = true

        let currentFiatAmountOut = fiatAmountOut
        let currentAmountOut = currentQuote?.quote.expectedBuyAmount

        let internalTokenIn = internalTokenIn
        self.internalTokenIn = internalTokenOut
        internalTokenOut = internalTokenIn

        if enteringFiat {
            fiatAmountIn = currentFiatAmountOut
        } else if let currentAmountOut, let tokenIn = self.internalTokenIn {
            // The buy amount can be more precise than the new sell token allows
            amountIn = currentAmountOut.roundedDown(decimal: tokenIn.decimals)
        } else {
            amountIn = currentAmountOut
        }
    }

    internal func flipPrice() {
        priceFlipped.toggle()
        syncPrice()
    }

    var percentAllAvailable: Bool {
        switch tokenIn?.type {
        case nil, .native, .derived, .addressType, .unsupported: false
        default: true
        }
    }

    func setAmountIn(percent: Int) {
        guard tokenInWalletState == .ready, let tokenIn, let availableBalance else {
            return
        }

        enteringFiat = false

        amountIn = (availableBalance * Decimal(percent) / 100).roundedDown(decimal: customDecimals ?? tokenIn.decimals)
    }

    /// Clears the field being typed in: the fiat amount in fiat mode (which clears the token amount through the sync), the token amount otherwise.
    func clearAmountIn() {
        if enteringFiat {
            fiatAmountIn = nil
        } else {
            amountIn = nil
        }

        clearUnparsedStrings()
    }

    /// Empties a field whose text holds no value, such as a lone decimal separator, which the syncs never rewrite.
    /// With the value already nil the string's own `didSet` stops at its guard: no mode switch, no other amount touched.
    private func clearUnparsedStrings() {
        if amountIn == nil, !amountString.isEmpty {
            amountString = ""
        }

        if fiatAmountIn == nil, !fiatAmountString.isEmpty {
            fiatAmountString = ""
        }
    }

    func stopAutoQuoting() {
        autoQuotingEnabled = false
        timer?.invalidate()

        if quotesTask != nil {
            quotesTask = nil
            quotesInterrupted = true
            quoting = false
        }
    }

    func autoQuoteIfRequired() {
        autoQuotingEnabled = true

        if quotesInterrupted {
            syncQuotes(silent: !quotes.isEmpty)
            return
        }

        guard !quoting, let nextQuoteTime else {
            return
        }

        let now = Date().timeIntervalSince1970

        if now > nextQuoteTime {
            syncQuotes(silent: true)
        } else {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: nextQuoteTime - now, repeats: false) { [weak self] _ in
                self?.syncQuotes(silent: true)
            }
        }
    }

    /// Both callbacks receive the quote that was validated, so the confirmation opens on that route and
    /// never on a `currentQuote` an auto-refresh replaced while the check was running.
    /// `onDiscarded` is called when the result is dropped because the inputs changed during the check, so the
    /// caller can resume the auto quoting it stopped; it is not called for a cancelled or superseded run.
    @MainActor
    internal func validateAndProceed(
        onSuccess: @escaping (Quote) -> Void,
        onRiskDetected: @escaping (AmlRiskResult, Quote) -> Void,
        onDiscarded: @escaping () -> Void = {}
    ) {
        guard let currentQuote, let tokenIn = internalTokenIn else {
            return
        }

        let validatedQuote = currentQuote
        // The inputs stay editable during the network check: a result for inputs the user has since
        // changed is dropped (the user taps again on the fresh quote).
        let validatedInputs = (tokenIn: internalTokenIn, tokenOut: internalTokenOut, amountIn: amountIn, key: currentQuote.key)

        // a run still in flight is superseded, by the debug shortcut too, so only one result is ever delivered
        cancelValidation()

        if let debuggingResult = localStorage.debuggingAmlCheckResult {
            onRiskDetected(debuggingResult, validatedQuote)
            return
        }

        let validationId = UUID()
        self.validationId = validationId
        validatingProvider = true
        let amountIn = amountIn ?? 0
        let quote = currentQuote.quote

        validationTask = Task { [weak self, provider = currentQuote.provider] in
            let hasNetworkError: Bool
            let inconclusive: Bool
            let trusted: Bool?

            do {
                // sender addresses only: the recipient is never part of the AML precheck
                trusted = try await provider.validateTrustedProvider(quote: quote, tokenIn: tokenIn, amountIn: amountIn)
                hasNetworkError = false
                inconclusive = false
            } catch USwapMultiSwapProvider.SwapError.amlCheckInconclusive {
                // the sender could not be determined: fails closed, unlike the backend's own "unprocessed"
                trusted = nil
                hasNetworkError = false
                inconclusive = true
            } catch {
                trusted = nil
                hasNetworkError = true
                inconclusive = false
            }

            // The task runs on the main actor: from here on there is no suspension point, so the id check,
            // the state reset and the callbacks happen in one stretch.
            // Cancelled or superseded: whoever did that already cleared the state.
            guard let self, self.validationId == validationId else {
                return
            }

            self.validationId = nil
            validationTask = nil
            validatingProvider = false

            let currentInputs = (tokenIn: internalTokenIn, tokenOut: internalTokenOut, amountIn: self.amountIn, key: self.currentQuote?.key)

            guard currentInputs.tokenIn == validatedInputs.tokenIn, currentInputs.tokenOut == validatedInputs.tokenOut,
                  currentInputs.amountIn == validatedInputs.amountIn, currentInputs.key == validatedInputs.key
            else {
                onDiscarded()
                return
            }

            guard !inconclusive else {
                onRiskDetected(.inconclusive, validatedQuote)
                return
            }

            guard !hasNetworkError else {
                onRiskDetected(.networkError, validatedQuote)
                return
            }

            guard let trusted else {
                onRiskDetected(.unprocessed, validatedQuote)
                return
            }

            if trusted {
                onSuccess(validatedQuote)
            } else {
                onRiskDetected(.dirty, validatedQuote)
            }
        }
    }

    /// Drops the running provider check, if any: its result never reaches the callbacks, and the button
    /// leaves its validating state.
    @MainActor
    internal func cancelValidation() {
        guard validationId != nil else {
            return
        }

        validationTask?.cancel()
        validationTask = nil
        validationId = nil
        validatingProvider = false
    }

    var sortedQuotes: [Quote] {
        MultiSwapQuoteSelector.sorted(quotes, by: quoteSortType)
    }
}

extension MultiSwapViewModel {
    var tokenInWalletState: TokenInWalletState {
        guard let internalTokenIn else {
            return .ready
        }

        if let adapterState {
            return adapterState.syncing && !spendMode.spendAllowed(state: adapterState) ? .syncing : .ready
        }

        if tokenInWalletActive {
            return .syncing
        }

        // a token the account can't hold keeps "Token Not Enabled"
        guard let account = accountManager.activeAccount, account.type.supports(token: internalTokenIn) else {
            return .ready
        }

        return .notEnabled
    }

    /// Enables the sell token. A chain not running yet asks its restore settings first, as Manage Wallets
    /// does: a restored account synced from scratch takes too long, and one synced from today misses its funds.
    func enableTokenIn() {
        guard let tokenIn = internalTokenIn, let account = accountManager.activeAccount,
              !walletManager.activeWallets.contains(where: { $0.token == tokenIn })
        else {
            return
        }

        let chainEnabled = walletManager.activeWallets.contains { $0.token.blockchainType == tokenIn.blockchainType }

        if !tokenIn.blockchainType.restoreSettingTypes.isEmpty, !chainEnabled {
            restoreSettingsService.approveSettings(token: tokenIn, account: account)
        } else {
            saveWallet(token: tokenIn, account: account)
        }
    }

    private func handleApproveRestoreSettings(token: Token, settings: RestoreSettings) {
        guard let account = accountManager.activeAccount else {
            return
        }

        if !settings.isEmpty {
            restoreSettingsService.save(settings: settings, account: account, blockchainType: token.blockchainType)
        }

        saveWallet(token: token, account: account)
    }

    private func saveWallet(token: Token, account: Account) {
        walletManager.save(wallets: [Wallet(token: token, account: account)])
        stat(page: .swap, event: .enableToken(token: token))
    }
}

extension MultiSwapViewModel {
    enum TokenInWalletState {
        case ready
        case notEnabled
        case syncing
    }

    private struct QuoteRoundKey: Equatable {
        let tokenIn: Token
        let tokenOut: Token
        let providerIds: Set<String>
    }

    public struct Quote: QuoteLike {
        public let provider: IMultiSwapProvider
        public let quote: MultiSwapQuote
        let timeState: SwapTimeState?

        /// The quote's identity on the screen: the provider and the venue the route is served by.
        public var key: String {
            "\(provider.id):\(quote.id)"
        }

        public var venue: SwapVenue {
            quote.venue
        }

        var expectedBuyAmount: Decimal {
            quote.expectedBuyAmount
        }

        var estimatedTime: TimeInterval? {
            quote.estimatedTime
        }
    }

    /// Always a single approximate value: the backend publishes no precision per venue.
    enum SwapTimeValue: Equatable {
        case approximate(TimeInterval)
    }

    enum SwapTimeState: Equatable {
        case neutral(SwapTimeValue)
        case attention(SwapTimeValue)

        var value: SwapTimeValue {
            switch self {
            case let .neutral(value), let .attention(value): return value
            }
        }

        var colorStyle: ColorStyle {
            switch self {
            case .neutral: return .secondary
            case .attention: return .warning
            }
        }
    }

    enum QuoteSortType: CaseIterable {
        case bestRate
        case bestTime

        var title: String {
            switch self {
            case .bestRate: return "swap.quotes.sort.best_rate".localized
            case .bestTime: return "swap.quotes.sort.best_time".localized
            }
        }
    }

    enum PriceImpactLevel {
        case negligible
        case low
        case normal
        case warning
        case forbidden

        private static let lowPriceImpact: Decimal = 1
        private static let normalPriceImpact: Decimal = 5
        private static let warningPriceImpact: Decimal = 10
        private static let forbiddenPriceImpact: Decimal = 50

        init(priceImpact: Decimal) {
            switch priceImpact {
            case 0 ..< Self.lowPriceImpact: self = .negligible
            case Self.lowPriceImpact ..< Self.normalPriceImpact: self = .low
            case Self.normalPriceImpact ..< Self.warningPriceImpact: self = .normal
            case Self.warningPriceImpact ..< Self.forbiddenPriceImpact: self = .warning
            default: self = .forbidden
            }
        }

        var valueLevel: ValueLevel {
            switch self {
            case .negligible, .low: return .regular
            case .normal: return .warning
            case .warning, .forbidden: return .error
            }
        }
    }

    enum AmlRiskResult: String, CaseIterable {
        case dirty
        case unprocessed
        case networkError
        /// The sender could not be determined, so nothing was checked: fails closed like `dirty`.
        case inconclusive

        var title: String {
            switch self {
            case .dirty, .unprocessed, .inconclusive: return "swap.aml.risk.title".localized
            case .networkError: return "swap.aml.connection.title".localized
            }
        }

        var description: String {
            switch self {
            case .dirty: return "swap.aml.risk.description".localized
            case .unprocessed: return "swap.aml.undefined.description".localized
            case .networkError: return "swap.aml.connection.description".localized
            case .inconclusive: return "swap.aml.inconclusive".localized
            }
        }

        var buttonTitle: String {
            switch self {
            case .dirty, .inconclusive: return "swap.aml.risk.button".localized
            case .unprocessed: return "swap.aml.undefined.button".localized
            case .networkError: return "swap.aml.connection.button".localized
            }
        }

        var icon: ComponentImage {
            switch self {
            case .dirty, .networkError, .inconclusive: return ThemeImage.error
            case .unprocessed: return ThemeImage.warning
            }
        }
    }
}

enum PriceImpact {
    static func display(value: Decimal) -> String {
        "-\(abs(value).rounded(decimal: 2).description)%"
    }
}

extension MultiSwapViewModel.Quote {
    init(provider: IMultiSwapProvider, quote: MultiSwapQuote) {
        self.init(provider: provider, quote: quote, timeState: nil)
    }
}

extension MultiSwapViewModel {
    /// Per-provider quote timeout; the `/v3/rate` request itself is cut at `USwapMultiSwapApi.rateTimeout`.
    static let quoteTimeout: TimeInterval = 30
    private static let timeWarningThreshold: TimeInterval = 30 * 60
    private static let timeWarningRatio: Double = 2

    private static func decorated(quotes: [Quote]) -> [Quote] {
        let times = quotes.compactMap { quote -> TimeInterval? in
            guard let time = quote.quote.estimatedTime, time > 0 else { return nil }
            return time
        }
        let baseline: TimeInterval? = times.count >= 2 ? times.min() : nil

        return quotes.map { item in
            Quote(
                provider: item.provider,
                quote: item.quote,
                timeState: timeState(for: item.quote.estimatedTime, baseline: baseline)
            )
        }
    }

    /// internal visibility intentional: pure function covered by unit tests via @testable import.
    static func timeState(for time: TimeInterval?, baseline: TimeInterval?) -> SwapTimeState? {
        guard let time, time > 0 else { return nil }
        let value: SwapTimeValue = .approximate(time)
        if warningTime(for: time, baseline: baseline) != nil {
            return .attention(value)
        }
        return .neutral(value)
    }

    /// internal visibility intentional: pure function covered by unit tests via @testable import.
    /// baseline == nil means no comparison context — single-provider rule (absolute threshold only).
    static func warningTime(for time: TimeInterval?, baseline: TimeInterval?) -> TimeInterval? {
        guard let time, time > 0, time > timeWarningThreshold else { return nil }
        guard let baseline, baseline > 0 else { return time }
        return time >= baseline * timeWarningRatio ? time : nil
    }
}
