import Foundation
import Testing
@testable import WalletCore

struct CrossPayFormStateTests {
    @Test func noReceiveTokenAsksForIt() {
        let state = Self.resolve(hasReceiveToken: false)

        #expect(state.button == .selectReceiveToken)
    }

    /// frames 13459:207131 and 13698:211918
    @Test func idleStateAsksForAmountAndPayToken() {
        let state = Self.resolve()

        #expect(state.payText == .selectToken)
        #expect(state.button == .enterAmount)
    }

    /// frame 13468:210055
    @Test func amountWithoutAddressAsksForAddress() {
        let state = Self.resolve(hasAmount: true)

        #expect(state.payText == .selectToken)
        #expect(state.button == .enterAddress)
    }

    /// frame 13698:212474
    @Test func amountAndAddressWithoutPayTokenAsksForPayToken() {
        let state = Self.resolve(hasAmount: true, hasAddress: true)

        #expect(state.payText == .selectToken)
        #expect(state.button == .selectPayToken)
    }

    @Test func payTokenWithoutQuoteShowsZero() {
        let state = Self.resolve(hasPayToken: true)

        #expect(state.payText == .amount(0, insufficient: false))
    }

    @Test func loadingShowsQuoting() {
        let state = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .loading)

        #expect(state.payText == .quoting)
        #expect(state.button == .quoting)
    }

    @Test func coveredQuoteEnablesNextWithSendData() {
        let withData = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .success(payAmount: 5), payBalance: 10, hasSendData: true)

        #expect(withData.payText == .amount(5, insufficient: false))
        #expect(withData.button == .next(enabled: true))

        let withoutData = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .success(payAmount: 5), payBalance: 10)

        #expect(withoutData.button == .next(enabled: false))
    }

    @Test func uncoveredQuoteIsInsufficient() {
        let state = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .success(payAmount: 15), payBalance: 10)

        #expect(state.payText == .amount(15, insufficient: true))
        #expect(state.button == .insufficientBalance)
    }

    @Test func tokenNotHeldIsInsufficient() {
        let state = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .success(payAmount: 15), payBalance: 0)

        #expect(state.payText == .amount(15, insufficient: true))
        #expect(state.button == .insufficientBalance)
    }

    @Test func unknownBalanceIsNotInsufficient() {
        let state = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .success(payAmount: 15), payBalance: nil)

        #expect(state.payText == .amount(15, insufficient: false))
        #expect(state.button == .next(enabled: false))
    }

    @Test func spendStepWinsOverInsufficientBalance() {
        let required = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .success(payAmount: 15), payBalance: 10, step: .required("Shield"))

        #expect(required.button == .stepRequired("Shield"))

        let pending = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .success(payAmount: 15), payBalance: 10, step: .pending("Shielding"))

        #expect(pending.button == .stepPending("Shielding"))
    }

    @Test func noRouteShowsItsTitle() {
        let state = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, quote: .error(.noRoute))

        #expect(state.payText == .error(CrossPayError.noRoute.title))
        #expect(state.button == .error(CrossPayError.noRoute.title))
    }

    @Test func unsupportedReceiveTokenShowsBeforePayToken() {
        let title = CrossPayError.tokenUnsupported.title

        let noAmount = Self.resolve(quote: .error(.tokenUnsupported))

        #expect(noAmount.payText == .error(title))
        #expect(noAmount.button == .enterAmount)

        let complete = Self.resolve(hasAmount: true, hasAddress: true, quote: .error(.tokenUnsupported))

        #expect(complete.payText == .error(title))
        #expect(complete.button == .error(title))
    }

    @Test func payWalletSyncStateWinsOverQuote() {
        let syncing = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, payWalletState: .syncing, quote: .success(payAmount: 5), payBalance: 10, hasSendData: true)

        #expect(syncing.button == .tokenSyncing)

        let notSynced = Self.resolve(hasAmount: true, hasAddress: true, hasPayToken: true, payWalletState: .notSynced, quote: .loading)

        #expect(notSynced.button == .tokenNotSynced)
    }

    @Test func offlineWinsOverEverything() {
        let state = Self.resolve(isReachable: false, hasReceiveToken: false, quote: .error(.noRoute))

        #expect(state.button == .noInternet)
    }
}

extension CrossPayFormStateTests {
    private static func resolve(
        isReachable: Bool = true,
        hasReceiveToken: Bool = true,
        hasAmount: Bool = false,
        hasAddress: Bool = false,
        hasPayToken: Bool = false,
        payWalletState: CrossPayFormState.PayWalletState = .ready,
        quote: CrossPayQuoteState? = nil,
        payBalance: Decimal? = nil,
        step: CrossPayFormState.Step? = nil,
        hasSendData: Bool = false
    ) -> CrossPayFormState {
        CrossPayFormState.resolve(
            isReachable: isReachable,
            hasReceiveToken: hasReceiveToken,
            hasAmount: hasAmount,
            hasAddress: hasAddress,
            hasPayToken: hasPayToken,
            payWalletState: payWalletState,
            quote: quote,
            payBalance: payBalance,
            step: step,
            hasSendData: hasSendData
        )
    }
}
