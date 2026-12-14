import Combine
import Foundation
import MarketKit

/// The Cross Pay tab of PreSendView: the amount and recipient are in the token the RECIPIENT receives,
/// priced live in the wallet's token. The quote is display-only — the confirmation screen commits its
/// own order, building the deposit transfer from a snapshot of the shared `handler`'s settings taken
/// here, on the main thread.
final class CrossPayPreSendViewModel: BasePreSendViewModel {
    private static let quoteDebounce: TimeInterval = 0.5

    private let service: CrossPayService?
    private var quoteTask: Task<Void, Never>?

    @Published private(set) var isSupported: Bool

    /// Preselected with the first popular token for the wallet's token; nil only when there is none.
    @Published private(set) var tokenOut: Token?

    /// Sheet binding for the token selector; the reset logic runs once in onSelect.
    @Published var selectedTokenOut: Token? {
        didSet {
            if let selectedTokenOut {
                onSelect(tokenOut: selectedTokenOut)
            }
        }
    }

    @Published private(set) var quoteState: QuoteState? {
        didSet {
            syncSendData()
            syncSpendStep()
        }
    }

    override var amount: Decimal? {
        didSet {
            if oldValue != amount {
                scheduleQuote()
            }
        }
    }

    /// The predefined address and amount belong to the sending chain and token, never carried over.
    init(wallet: Wallet, handler: IPreSendHandler?, spendStepHandler: ISpendStepHandler?, service: CrossPayService?) {
        self.service = service
        isSupported = Self.isSupported(token: wallet.token, service: service)

        // No receive token yet, so no coin price to subscribe to.
        super.init(wallet: wallet, handler: handler, spendStepHandler: spendStepHandler, predefinedAddress: nil, amount: nil, initialInputToken: nil)

        // Until the asset map lands the tab stays hidden; a pending quote stays in Loading and is
        // re-scheduled here.
        service?.syncAssets()
        service?.assetsSyncPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.onAssetsSync() }
            .store(in: &cancellables)

        AppStateManager.instance.$swapEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncSupported() }
            .store(in: &cancellables)

        // As on Android: the first popular token for the source (a native coin gets its chain's USDT, a token
        // its chain's native coin). One the provider cannot route shows "not supported" once selected;
        // a chain that is never a supported recipient is skipped, so the tab does not open on that error.
        if let defaultTokenOut = MultiSwapPopularTokenResolver.tokens(for: wallet.token)
            .first(where: { $0.blockchainType.supportsPrivateSend })
        {
            // didSet does not fire from the class's own init, so the selection is applied directly
            selectedTokenOut = defaultTokenOut
            onSelect(tokenOut: defaultTokenOut)
        }
    }

    deinit {
        quoteTask?.cancel()
    }

    var tokenIn: Token {
        token
    }

    override var inputToken: Token? {
        tokenOut
    }

    override var addressToken: Token? {
        tokenOut
    }

    /// CrossPay pays through a swap route, chosen only once the recipient is known, so no route rule applies yet.
    override var addressWalletsPurpose: OtherWalletAddresses.Purpose {
        .swap
    }

    /// The recipient is on the destination chain, so there is no source address to compare against.
    override var addressFromAddress: String? {
        nil
    }

    override var balancePercents: [Int] {
        []
    }

    /// The amount is in the receive token, so the sent token's balance cannot fill it.
    override var maxAmountEnabled: Bool {
        false
    }

    /// Rounded DOWN to the receive token's precision: an over-precise value could never pass the
    /// strict exactness check at preview.
    override func roundedInput(_ amount: Decimal?) -> Decimal? {
        guard let amount, let tokenOut else {
            return amount
        }

        return amount.roundedDown(decimal: tokenOut.decimals)
    }

    override func setAmountIn(percent _: Int) {}

    /// The amount leaving the wallet is the quoted pay amount, not the typed amount in the receive token.
    override func syncSpendStep() {
        guard case let .success(payAmount) = quoteState else {
            spendStep = nil
            return
        }

        spendStep = spendStepHandler?.step(amount: payAmount)
    }

    /// Never calls `handler.set(address:)`: the shared handler's address-dependent state belongs to the
    /// Standard tab, and the deposit address does not exist until the order is committed.
    /// A ZEC recipient narrows the usable routes, so a changed one re-quotes; other chains have one address kind.
    override func didChangeAddress() {
        if tokenOut?.blockchainType == .zcash {
            scheduleQuote()
        }
    }

    override func syncSendData() {
        if case let .error(error) = quoteState {
            cautions = [CautionNew(text: error.errorDescription ?? "cross_pay.error.commit_failed".localized, type: .error)]
        } else {
            cautions = []
        }

        guard isSupported, let tokenOut, let amount, amount > 0, let resolvedAddress, case let .success(payAmount) = quoteState else {
            sendData = nil
            return
        }

        if let availableBalance, payAmount > availableBalance {
            sendData = nil
            return
        }

        let request = CrossPayRequest(
            tokenIn: tokenIn,
            tokenOut: tokenOut,
            recipient: resolvedAddress.address,
            amount: amount,
            depositSettings: handler?.depositSettingsSnapshot
        )

        // the recipient, saved to the recent addresses under the destination chain (`addressToken`) after the send
        sendData = ExtendedSendData(sendData: .crossPay(request: request), address: resolvedAddress.address)
    }

    override var buttonState: PreSendButtonState {
        guard isReachable, let adapterState, adapterState.isSynced else {
            return super.buttonState
        }

        if tokenOut == nil {
            return PreSendButtonState(title: "cross_pay.select_token".localized, disabled: true, showProgress: false)
        }

        // An unsupported pair is known before an amount, and no amount would make it payable
        if case .error = quoteState {
            return PreSendButtonState(title: "cross_pay.unavailable".localized, disabled: true, showProgress: false)
        }

        if amount == nil {
            return PreSendButtonState(title: "send.enter_amount".localized, disabled: true, showProgress: false)
        }

        switch quoteState {
        case .loading:
            return PreSendButtonState(title: "cross_pay.quoting".localized, disabled: true, showProgress: true)
        case .error:
            return PreSendButtonState(title: "cross_pay.unavailable".localized, disabled: true, showProgress: false)
        case let .success(payAmount):
            switch spendStep {
            case let .required(title):
                return PreSendButtonState(title: title, disabled: false, showProgress: false, style: .secondary, identifier: TestTags.sendAction)
            case let .pending(title, _):
                return PreSendButtonState(title: title, disabled: true, showProgress: true, identifier: TestTags.sendAction)
            case nil:
                if let availableBalance, payAmount > availableBalance {
                    return PreSendButtonState(title: "send.insufficient_balance".localized, disabled: true, showProgress: false)
                }
            }
        case .none:
            ()
        }

        if resolvedAddress == nil {
            return PreSendButtonState(title: "send.address.enter_address".localized, disabled: true, showProgress: false)
        }

        return PreSendButtonState(title: "send.next_button".localized, disabled: sendData == nil, showProgress: false)
    }

    /// A nil service yields false permanently, so an app that never wires Cross Pay is unaffected.
    static func isSupported(token: Token, service: CrossPayService?) -> Bool {
        guard let service, PrivateSendHandlerProvider.baseToken(token: token) != nil else {
            return false
        }

        // The payment is funded through the swap rail, so it sits behind the same gate as swapping.
        guard AppStateManager.instance.swapEnabled else {
            return false
        }

        // Before the catalog lands every token would read unsupported (or, for a bare-address EVM token,
        // supported without the catalog's identifier), so the tab waits for it.
        return service.isCatalogLoaded && service.supports(token: token)
    }
}

extension CrossPayPreSendViewModel {
    enum QuoteState: Equatable {
        case loading
        // What the sender pays in tokenIn for the entered exact output.
        case success(payAmount: Decimal)
        case error(CrossPayError)

        static func == (lhs: QuoteState, rhs: QuoteState) -> Bool {
            switch (lhs, rhs) {
            case (.loading, .loading): return true
            case let (.success(lhsAmount), .success(rhsAmount)): return lhsAmount == rhsAmount
            case let (.error(lhsError), .error(rhsError)): return lhsError.errorDescription == rhsError.errorDescription
            default: return false
            }
        }
    }
}

private extension CrossPayPreSendViewModel {
    func onAssetsSync() {
        syncSupported()

        // nil too: a token selected before the asset map landed is checked now; an "unsupported" read
        // before the catalog was complete is re-checked against the loaded one, and so is a "no route":
        // before the provider list syncs no venue has an execution type, so every route is dropped
        if quoteState == .loading || quoteState == nil || quoteState == .error(.tokenUnsupported) || quoteState == .error(.noRoute) {
            scheduleQuote()
        }
    }

    func syncSupported() {
        let isSupported = Self.isSupported(token: token, service: service)

        guard isSupported != self.isSupported else {
            return
        }

        self.isSupported = isSupported

        if isSupported {
            syncSendData()
        } else {
            quoteTask?.cancel()
            quoteState = nil
        }
    }

    func onSelect(tokenOut token: Token) {
        guard tokenOut != token else {
            return
        }

        let blockchainChanged = tokenOut?.blockchainType != token.blockchainType

        tokenOut = token

        quoteTask?.cancel()
        quoteState = nil

        // The amount belongs to the previous token, and the recipient to its chain — never carried over.
        resetAmountInput()

        if blockchainChanged {
            set(address: nil)
        }

        subscribeCoinPrice(token: token)
        // the cleared amount does not re-quote when it was already empty
        scheduleQuote()
        syncSendData()
    }

    func scheduleQuote() {
        quoteTask?.cancel()

        guard isSupported, let tokenOut else {
            quoteState = nil
            return
        }

        // A pair the provider cannot route is known without an amount, so it shows on selecting the
        // token. Only once the asset map has landed: before that every token would read unsupported.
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

        let tokenIn = tokenIn
        // A ZEC recipient decides which routes are usable, so it is part of a ZEC quote. Other chains have
        // one address kind and do not re-quote on an address change, so their recipient stays out of it.
        let recipient = tokenOut.blockchainType == .zcash ? resolvedAddress?.address : nil

        guard tokenOut != tokenIn else {
            quoteState = .error(.tokenUnsupported)
            return
        }

        quoteState = .loading

        quoteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.quoteDebounce * 1_000_000_000))
            guard !Task.isCancelled else { return }

            // Catalog not landed yet: re-kick the sync (deduped and expiration-guarded in the catalog,
            // so a failed fetch gets retried) and stay in Loading until it publishes.
            guard service.isCatalogLoaded else {
                service.syncAssets()
                return
            }

            let state: QuoteState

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
                // The token or amount changed while quoting: this result is stale.
                guard !Task.isCancelled, let self, self.tokenOut == tokenOut, self.amount == amount,
                      (tokenOut.blockchainType == .zcash ? resolvedAddress?.address : nil) == recipient
                else {
                    return
                }

                quoteState = state
            }
        }
    }
}
