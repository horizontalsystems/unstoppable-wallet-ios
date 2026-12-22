import Combine
import Foundation
import MarketKit

class MultiSwapSendHandler: SendHandler {
    override class func instance(sendData: WalletCore.SendData) -> ISendHandler? {
        guard case let .swap(tokenIn, tokenOut, amountIn, provider, multiSwapQuote, recipientHolder) = sendData else { return nil }
        return instance(tokenIn: tokenIn, tokenOut: tokenOut, amountIn: amountIn, provider: provider, multiSwapQuote: multiSwapQuote, recipientHolder: recipientHolder)
    }

    private let currencyManager = Core.shared.currencyManager
    private let marketKit = Core.shared.marketKit
    private let accountManager = Core.shared.accountManager
    private let walletManager = Core.shared.walletManager
    private let restoreSettingsManager = Core.shared.restoreSettingsManager
    private let swapHistoryManager = Core.shared.swapHistoryManager
    private let mevProtectionHelper = MevProtectionHelper()

    let baseToken: Token
    let tokenIn: Token
    let tokenOut: Token
    let amountIn: Decimal
    let provider: IMultiSwapProvider
    /// The dry quote the caller picked on the quotes screen, handed back to `provider.confirmationQuote(quote:)`:
    /// its `id` names the venue, its `zcashAddressRules` decide which ZEC recipient is accepted.
    let multiSwapQuote: MultiSwapQuote

    private var slippage = MultiSwapSlippage.default

    // Shared with the swap screen: an edit here must be visible to the pre-confirmation
    // recipient page, which pre-fills from the same box when the user returns to it.
    private let recipientHolder: SwapExternalRecipientHolder
    private var recipient: String? {
        get { recipientHolder.address }
        set { recipientHolder.address = newValue }
    }

    /// tokenOut the account can't hold — the recipient was entered before confirmation,
    /// is mandatory and must not be cleared (there is no own-wallet address to fall back to)
    private var recipientRequired: Bool {
        guard let accountType = accountManager.activeAccount?.type else {
            return false
        }

        return !accountType.supports(token: tokenOut)
    }

    /// The account the confirmation opened under, pinned when the handler is built: every quote and the send must
    /// match it, and the swap is recorded under it even if the user switches accounts while the send is in flight.
    private let broadcasterAccount: Account?

    /// Resolved once per confirmation, for `broadcasterAccount`: the mechanism is fixed by (chain, account)
    private let broadcaster: ISwapBroadcaster?

    private let refreshSubject = PassthroughSubject<Void, Never>()

    init(baseToken: Token, tokenIn: Token, tokenOut: Token, amountIn: Decimal, provider: IMultiSwapProvider, multiSwapQuote: MultiSwapQuote, recipientHolder: SwapExternalRecipientHolder) {
        self.baseToken = baseToken
        self.tokenIn = tokenIn
        self.tokenOut = tokenOut
        self.amountIn = amountIn
        self.provider = provider
        self.multiSwapQuote = multiSwapQuote
        self.recipientHolder = recipientHolder

        let account = Core.shared.accountManager.activeAccount
        broadcasterAccount = account
        broadcaster = account.flatMap {
            try? SwapBroadcasterFactory.broadcaster(blockchainType: tokenIn.blockchainType, account: $0)
        }
    }
}

extension MultiSwapSendHandler: ISendHandler {
    var syncingText: String? {
        "swap.confirmation.quoting".localized
    }

    var expirationDuration: Int? {
        broadcaster?.expirationDuration ?? 15
    }

    // The confirmation quote has no side effects (USwap previews; the order is created by
    // `provider.commit(finalQuote:)` when the user slides), so it is silently re-requested on expiry.
    var autoRefreshEnabled: Bool {
        true
    }

    var menuItems: [SendMenuItem] {
        var menuItems = [SendMenuItem]()

        if provider.slippageSupported(tokenIn: tokenIn, tokenOut: tokenOut) {
            menuItems.append(
                .init(label: "swap.confirmation.slippage_tolerance".localized) { [weak self] in
                    guard let self else {
                        return
                    }

                    Coordinator.shared.present { _ in
                        MultiSwapSlippageView(slippage: self.slippage) { [weak self] slippage in
                            self?.slippage = slippage
                            self?.refreshSubject.send()
                        }
                    }
                }
            )
        }

        menuItems.append(
            .init(label: "swap.confirmation.set_recipient".localized) { [weak self] in
                guard let self else {
                    return
                }

                // A ZEC recipient follows the route's own `addressRules.destination` (forced to transparent
                // for a vault deposit from an OP_RETURN-memo chain): the same kind the preview request names.
                let rule = USwapMultiSwapProvider.zcashRecipientRule(quote: multiSwapQuote, tokenIn: tokenIn, tokenOut: tokenOut)

                Coordinator.shared.present { _ in
                    MultiSwapRecipientView(
                        address: self.recipient,
                        token: self.tokenOut,
                        allowRemoval: !self.recipientRequired,
                        zcashRecipientRule: rule
                    ) { [weak self] recipient in
                        guard let self else {
                            return
                        }

                        // a mandatory external recipient can be changed but never cleared
                        if recipient == nil, recipientRequired {
                            return
                        }

                        self.recipient = recipient
                        refreshSubject.send()
                    }
                }
            }
        )

        return menuItems
    }

    var refreshPublisher: AnyPublisher<Void, Never>? {
        refreshSubject.eraseToAnyPublisher()
    }

    func sendData(transactionSettings: TransactionSettings?) async throws -> ISendData {
        guard let account = accountManager.activeAccount else {
            throw SendError.noActiveAccount
        }

        guard !account.watchAccount else {
            throw SwapBroadcasterError.noBroadcaster
        }

        // Not the account the screen was opened for: refuse before requesting a preview.
        guard account.id == broadcasterAccount?.id else {
            throw SendError.noActiveAccount
        }

        let quote = try await provider.confirmationQuote(
            quote: multiSwapQuote,
            tokenIn: tokenIn,
            tokenOut: tokenOut,
            amountIn: amountIn,
            slippage: slippage,
            recipient: recipient,
            transactionSettings: transactionSettings
        )

        guard let broadcaster else {
            throw SwapBroadcasterError.noBroadcaster
        }

        // The order's payout, refund and source addresses are resolved from the live active account while the
        // preview is built: refuse it if the account changed during the request (`account` is the pinned one).
        guard accountManager.activeAccount?.id == account.id else {
            throw SendError.noActiveAccount
        }

        // MEV eligibility rides on the quote (set by the provider when it builds the quote); the toggle itself
        // is read live at submit-time by the broadcaster (routing flag, not tx content)
        let otherSections = quote.mevProtectionAllowed ? [mevProtectionHelper.section()] : []

        // the executable is built at send time: commit may rebuild the quote (transfer providers)
        // the amount previewed, which the provider may have lowered from the entered one
        return SendData(tokenIn: tokenIn, tokenOut: tokenOut, amountIn: quote.sellAmount ?? amountIn, quote: quote, broadcaster: broadcaster, otherSections: otherSections)
    }

    func send(data: ISendData) async throws {
        guard let data = data as? SendData else {
            throw SendError.invalidData
        }

        // Second layer: the order's addresses come from the account active when the preview was built (commit
        // reuses them), and the broadcaster funds it from the pinned account: after a switch, refuse before committing.
        guard let broadcasterAccount, accountManager.activeAccount?.id == broadcasterAccount.id else {
            throw SendError.noActiveAccount
        }

        // Creates the order. On failure the token is never reused: the reason is toasted and a fresh
        // preview is requested, so the screen simply shows the new quote (no error sheet).
        let commitment: SwapCommitment
        do {
            commitment = try await provider.commit(finalQuote: data.quote)
        } catch {
            let message = Self.commitFailureMessage(error)
            await MainActor.run { HudHelper.instance.show(banner: .error(string: message)) }
            refreshSubject.send()
            throw CommitFailedError(underlying: error)
        }

        // commit, prepare and submit pick adapters from the live active account: after a switch during the commit
        // request, refuse before funding. Nothing is broadcast yet; the unfunded order expires server-side.
        guard accountManager.activeAccount?.id == broadcasterAccount.id else {
            refreshSubject.send()
            throw SendError.noActiveAccount
        }

        let result: BroadcastResult
        do {
            let executable = commitment.quote.executable(tokenIn: tokenIn)
            let prepared = try await data.broadcaster.prepare(executable)
            result = try await data.broadcaster.submit(prepared)
        } catch {
            // The transaction may be on the network: the swap is saved as pending and its provider order tracked, as
            // after a broadcast. No re-preview; SendViewModel blocks any further send from this screen.
            if error.isMaybeSent {
                saveSwap(commitment: commitment, amountIn: data.amountIn, txHash: nil, trackingHandle: nil, account: broadcasterAccount)
                enableTokenOutWallet(account: broadcasterAccount)
                throw error
            }

            // The order exists and the preview is consumed: re-preview so a retry never reuses
            // the committed quote (the unfunded order expires server-side).
            refreshSubject.send()
            throw error
        }

        saveSwap(commitment: commitment, amountIn: data.amountIn, txHash: result.txHash, trackingHandle: result.trackingHandle, account: broadcasterAccount)

        // Best-effort and off the critical path: funds have moved, so the screen must not wait on
        // the report. The track call carries the hash as a fallback.
        if let providerSwapId = commitment.providerSwapId, let txHash = result.txHash {
            Task { [provider] in
                do {
                    try await provider.reportInboundTxHash(providerSwapId: providerSwapId, txHash: txHash)
                } catch {
                    Core.instance?.logError(message: "swap signed report failed: \(error)", save: false)
                }
            }
        }

        enableTokenOutWallet(account: broadcasterAccount)
    }

    /// The received token's wallet, so the swap shows up when it lands. Externally-delivered swaps must not auto-enable a
    /// wallet the account can't hold. Only while the sending account is still the active one: the active wallets
    /// and their save path belong to the active account.
    private func enableTokenOutWallet(account: Account) {
        guard accountManager.activeAccount?.id == account.id,
              !walletManager.activeWallets.contains(where: { $0.token == tokenOut }),
              account.type.supports(token: tokenOut)
        else {
            return
        }

        restoreSettingsManager.saveDefaultSettingsIfNeeded(account: account, blockchainType: tokenOut.blockchainType)

        let wallet = Wallet(token: tokenOut, account: account)
        walletManager.save(wallets: [wallet])
    }

    /// Persist the pending swap record after a successful broadcast, keyed by the submitted
    /// transaction hash and/or the broadcaster's tracking handle, under the account that sent it.
    private func saveSwap(commitment: SwapCommitment, amountIn: Decimal, txHash: String?, trackingHandle: String?, account: Account) {
        let quote = commitment.quote
        let swap = Swap(
            uid: UUID().uuidString,
            txHash: txHash,
            trackingHandle: trackingHandle,
            accountId: account.id,
            // the venue, not the provider instance: history names it and tracking goes through the single provider anyway
            providerId: multiSwapQuote.venue.id,
            status: .pending,
            tokenIn: tokenIn,
            tokenOut: tokenOut,
            amountIn: amountIn,
            amountOut: quote.amountOut,
            recipient: quote.recipient,
            toAddress: quote.recipient ?? quote.toAddress,
            depositAddress: quote.depositAddress,
            providerSwapId: commitment.providerSwapId,
            sourceAddress: nil,
            refundAddress: quote.refundAddress,
            estimatedTime: quote.estimatedTime,
            date: Date(),
            fromAsset: nil,
            toAsset: nil,
            legs: nil,
            pauseReason: nil
        )

        swapHistoryManager.save(swap: swap)
    }

    /// What the toast says when the order could not be created: the server's discriminator when it
    /// names one, the server's own text for a blacklisted or refused address, a generic line otherwise.
    static func commitFailureMessage(_ error: Error) -> String {
        switch error {
        case let USwapMultiSwapProvider.SwapError.addressBlacklisted(message),
             let USwapMultiSwapProvider.SwapError.previewAddressRejected(message):
            return message.isEmpty ? "swap.confirmation.commit.failed".localized : message
        default:
            break
        }

        switch (error as? USwapMultiSwapApi.CommitError)?.status {
        case "rate_changed":
            return "swap.confirmation.commit.rate_changed".localized
        case "refresh_required":
            return "swap.confirmation.commit.refresh_required".localized
        default:
            return "swap.confirmation.commit.failed".localized
        }
    }
}

extension MultiSwapSendHandler {
    class SendData: ISendData {
        let tokenIn: Token
        let tokenOut: Token
        let amountIn: Decimal
        let quote: SwapFinalQuote
        let broadcaster: ISwapBroadcaster
        let otherSections: [SendDataSection]

        init(tokenIn: Token, tokenOut: Token, amountIn: Decimal, quote: SwapFinalQuote, broadcaster: ISwapBroadcaster, otherSections: [SendDataSection]) {
            self.tokenIn = tokenIn
            self.tokenOut = tokenOut
            self.amountIn = amountIn
            self.quote = quote
            self.broadcaster = broadcaster
            self.otherSections = otherSections
        }

        var feeData: FeeData? {
            quote.feeData
        }

        var canSend: Bool {
            quote.canSwap
        }

        var rateCoins: [Coin] {
            [tokenIn.coin, tokenOut.coin]
        }

        var customSendButtonTitle: String? {
            nil
        }

        func cautions(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [CautionNew] {
            quote.cautions(baseToken: baseToken) + priceImpactCautions(baseToken: baseToken, currency: currency, rates: rates)
        }

        private func priceImpact(baseToken _: Token, currency _: Currency, rates: [String: Decimal]) -> Decimal? {
            let fiatAmountIn = rates[tokenIn.coin.uid].map { amountIn * $0 }
            let fiatAmountOut = rates[tokenOut.coin.uid].map { quote.amountOut * $0 }

            if let fiatAmountIn, let fiatAmountOut, fiatAmountIn != 0, fiatAmountIn > fiatAmountOut {
                return (fiatAmountOut * 100 / fiatAmountIn) - 100
            }

            return nil
        }

        private func priceImpactCautions(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [CautionNew] {
            var cautions = [CautionNew]()

            if let priceImpact = priceImpact(baseToken: baseToken, currency: currency, rates: rates) {
                let level = MultiSwapViewModel.PriceImpactLevel(priceImpact: abs(priceImpact))

                switch level {
                case .warning: cautions.append(.init(title: "swap.price_impact".localized, text: "swap.confirmation.impact_high".localized(PriceImpact.display(value: priceImpact)), type: .warning))
                case .forbidden: cautions.append(.init(title: "swap.price_impact".localized, text: "swap.confirmation.impact_too_high".localized(PriceImpact.display(value: priceImpact)), type: .error))
                default: ()
                }
            }

            return cautions
        }

        func flowSection(baseToken _: Token, currency: Currency, rates: [String: Decimal]) -> SendDataSection {
            .init([
                .amount(
                    token: tokenIn,
                    appValueType: .regular(appValue: AppValue(token: tokenIn, value: amountIn)),
                    currencyValue: rates[tokenIn.coin.uid].map { CurrencyValue(currency: currency, value: amountIn * $0) }
                ),
                .amount(
                    token: tokenOut,
                    appValueType: .regular(appValue: AppValue(token: tokenOut, value: quote.amountOut)),
                    currencyValue: rates[tokenOut.coin.uid].map { CurrencyValue(currency: currency, value: quote.amountOut * $0) }
                ),
            ], isFlow: true)
        }

        func sections(baseToken: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
            var fields: [SendField] = []

            fields.append(
                .price(
                    title: "swap.price".localized,
                    tokenA: tokenIn,
                    tokenB: tokenOut,
                    amountA: amountIn,
                    amountB: quote.amountOut
                )
            )

            if let priceImpact = priceImpact(baseToken: baseToken, currency: currency, rates: rates) {
                let level = MultiSwapViewModel.PriceImpactLevel(priceImpact: abs(priceImpact))

                switch level {
                case .normal, .warning, .forbidden:
                    fields.append(
                        .simpleValue(
                            title: ComponentInformedTitle("swap.price_impact".localized, info: InfoDescription(
                                title: "swap.price_impact".localized,
                                description: "swap.price_impact.info".localized
                            )),
                            value: ComponentText(text: PriceImpact.display(value: priceImpact), colorStyle: level.valueLevel.colorStyle)
                        )
                    )
                default: ()
                }
            }

            fields.append(contentsOf: quote.fields(
                tokenIn: tokenIn,
                tokenOut: tokenOut,
                baseToken: baseToken,
                currency: currency,
                tokenInRate: rates[tokenIn.coin.uid],
                tokenOutRate: rates[tokenOut.coin.uid],
                baseTokenRate: rates[baseToken.coin.uid]
            ))

            fields.append(contentsOf: quote.feeFields(baseToken: baseToken, currency: currency, baseTokenRate: rates[baseToken.coin.uid]))

            return [
                flowSection(baseToken: baseToken, currency: currency, rates: rates),
                .init(fields, isMain: false),
            ] + otherSections
        }
    }

    /// The order could not be created; the handler already toasted the reason and re-previewed.
    struct CommitFailedError: IHandledSendError {
        let underlying: Error
    }

    enum SendError: Error {
        case invalidData
        case invalidTransactionData
        case noGasLimit
        case noGasPrice
        case noBitcoinAdapter
        case noSendParameters
        case noActiveAccount

        case unsupportedTokenIn
        case unsupportedTokenOut
        case noCommonProvider
        case noRoutes
        case noTransactionData
        case noInboundAddress
    }
}

extension MultiSwapSendHandler {
    static func instance(tokenIn: Token, tokenOut: Token, amountIn: Decimal, provider: IMultiSwapProvider, multiSwapQuote: MultiSwapQuote, recipientHolder: SwapExternalRecipientHolder) -> MultiSwapSendHandler? {
        guard let baseToken = baseToken(tokenIn: tokenIn) else {
            return nil
        }

        return MultiSwapSendHandler(baseToken: baseToken, tokenIn: tokenIn, tokenOut: tokenOut, amountIn: amountIn, provider: provider, multiSwapQuote: multiSwapQuote, recipientHolder: recipientHolder)
    }

    static func baseToken(tokenIn: Token) -> Token? {
        switch tokenIn.type {
        case .native, .derived, .addressType:
            return tokenIn
        case .eip20, .spl, .jetton, .stellar, .zanoAsset, .thorChainAsset, .xrpAsset, .nep141:
            return try? Core.shared.marketKit.token(query: TokenQuery(blockchainType: tokenIn.blockchainType, tokenType: .native))
        case .unsupported:
            return nil
        }
    }
}
