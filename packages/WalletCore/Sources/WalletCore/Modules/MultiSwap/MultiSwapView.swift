import Foundation
import Kingfisher
import MarketKit
import SwiftUI

struct MultiSwapView: View {
    @ObservedObject var viewModel: MultiSwapViewModel
    @ObservedObject var splitViewModel: SplitSwapViewModel
    @ObservedObject var crossPayViewModel: CrossPayViewModel
    @Binding var sendPresented: Bool
    @Binding var splitRecipientsPresented: Bool
    @Binding var crossPayConfirmation: CrossPayConfirmation?
    var autoFocus = false

    @FocusState var focusedField: FocusField?
    @State var currentTab: MultiSwapTab = .standard
    /// The Routes screen stops quoting and is the only such screen that can open while a provider check runs
    /// (the button is disabled during the check): a dropped check result must not resume quoting under it
    @State private var routesPresented = false

    private var isInputActive: Bool {
        focusedField != nil
    }

    /// nil on the CrossPay tab, which has its own view model
    private var activeViewModel: MultiSwapViewModel? {
        switch currentTab {
        case .standard: return viewModel
        case .privateSwap: return splitViewModel
        case .crossPay: return nil
        }
    }

    private var tabs: [MultiSwapTab] {
        [.standard] + (splitViewModel.splitAvailable ? [.privateSwap] : []) + (crossPayViewModel.isAvailable ? [.crossPay] : [])
    }

    var body: some View {
        ThemeView(style: .list) {
            VStack(spacing: 0) {
                if tabs.count > 1 {
                    FolderTabHeaderView(items: tabs, currentItem: $currentTab) {
                        FolderTabHeaderView.Tab(title: $0.title, icon: $0.icon, accessibilityIdentifier: $0.identifier)
                    }
                    .id(tabs)
                }

                FolderTabContentView(items: tabs, currentItem: currentTab) { tab in
                    switch tab {
                    case .standard: tabView(tab: tab, vm: viewModel, privateSwap: false)
                    case .privateSwap: tabView(tab: tab, vm: splitViewModel, privateSwap: true)
                    case .crossPay:
                        CrossPayTabView(viewModel: crossPayViewModel, focusedField: $focusedField) { confirmation in
                            crossPayConfirmation = confirmation
                        }
                    }
                }
            }
        }
        .onChange(of: currentTab) { _, tab in
            onChange(tab: tab)
        }
        .onChange(of: tabs) { _, tabs in
            // the provider list lost its split provider, or CrossPay became unavailable, mid-session: fall back to
            // Standard, which stops split quoting
            if !tabs.contains(currentTab) {
                currentTab = .standard
            }
        }
        .onAppear {
            // the hidden tab's view model starts with auto quoting enabled: stop it, so provider
            // changes are deferred until the tab is shown
            switch currentTab {
            case .standard:
                splitViewModel.stopAutoQuoting()
                viewModel.autoQuoteIfRequired()
            case .privateSwap:
                viewModel.stopAutoQuoting()
                resumeSplitQuoting()
            case .crossPay:
                viewModel.stopAutoQuoting()
                splitViewModel.stopAutoQuoting()
            }
        }
        .onTransitionEnd {
            // once the sheet (or push) has finished opening, so the keyboard rises on its own, not with the screen.
            // Once per screen: a tab shown later, or a return from a pushed screen, does not take the focus
            if autoFocus {
                focusedField = .amount(currentTab)
            }
        }
        .onDisappear {
            // a check still running when the screen is left (another main tab, or the screen closed) is
            // dropped: its result would open a confirmation or risk sheet over a screen that isn't shown.
            // Every screen a result opens is opened after the check has ended, so this never drops one
            // the user is still waiting on.
            viewModel.cancelValidation()
            splitViewModel.cancelValidation()
            viewModel.stopAutoQuoting()
            splitViewModel.stopAutoQuoting()
        }
    }

    /// The Standard and Split tabs share the layout; the Split tab only adds the "Split Swap" alert card. The quote's
    /// cautions and that card form the block at the bottom of the form area, above the button, hidden while the
    /// keyboard is up (see BottomAnchoredScrollContent); the suggested-path banner stays under the form
    private func tabView(tab: MultiSwapTab, vm: MultiSwapViewModel, privateSwap: Bool) -> some View {
        let cautions = vm.currentQuote?.quote.cautions() ?? []

        return BottomFloatingWrapper {
            ScrollView {
                BottomAnchoredScrollContent(hasCards: !cautions.isEmpty || privateSwap) {
                    VStack(spacing: 16) {
                        VStack(spacing: 0) {
                            MultiSwapInputSection(viewModel: vm, tab: tab, focusedField: $focusedField, allowExternalReceive: true)

                            if let currentQuote = vm.currentQuote {
                                quoteList(quote: currentQuote, vm: vm)
                            }
                        }

                        if let path = vm.suggestedPath {
                            MultiSwapSuggestedPathView(path: path) { token in
                                vm.tokenOut = token
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                } cards: {
                    CautionCardsView(cautions: cautions, identifier: TestTags.swapCaution)

                    if privateSwap {
                        AlertCardView(.init(icon: "info_filled", title: "swap.private.caution.title".localized, text: "swap.private.caution.text".localized, type: .regular))
                    }
                }
            }
            .onTapGesture {
                focusedField = nil
            }
            .animation(.easeOut(duration: 0.25), value: cautions.count)
        } bottomContent: {
            buttonView(vm: vm)
        }
        .animation(.easeOut(duration: 0.25), value: isInputActive)
    }

    private func onChange(tab: MultiSwapTab) {
        // deferred like the resign in `FolderTabContentView`: clearing focus inside the tab-switch update would hide
        // the keyboard re-entrantly and make the header's tab titles jump
        DispatchQueue.main.async {
            focusedField = nil
        }

        // the left tab's provider check is dropped: its result would open that tab's confirmation or risk
        // sheet under the shown tab's header
        switch tab {
        case .standard:
            splitViewModel.cancelValidation()
            splitViewModel.stopAutoQuoting()
            viewModel.autoQuoteIfRequired()
        case .privateSwap:
            viewModel.cancelValidation()
            viewModel.stopAutoQuoting()
            resumeSplitQuoting()
        case .crossPay:
            // CrossPay has no auto-refresh loop of its own: both swap tabs stop
            viewModel.cancelValidation()
            viewModel.stopAutoQuoting()
            splitViewModel.cancelValidation()
            splitViewModel.stopAutoQuoting()
        }
    }

    /// Resumes quoting on the view model a sheet was opened from, only while its tab is still shown:
    /// a hidden tab's quoting stays stopped (see `onChange(tab:)`)
    private func resumeQuoting(vm: MultiSwapViewModel) {
        guard vm === activeViewModel else {
            return
        }

        vm.autoQuoteIfRequired()
    }

    /// `autoQuoteIfRequired` only re-runs an interrupted or expired round: the first entry into the
    /// Private tab, with no quote yet, has to start one
    private func resumeSplitQuoting() {
        splitViewModel.autoQuoteIfRequired()

        if splitViewModel.quotes.isEmpty, !splitViewModel.quoting {
            splitViewModel.syncQuotes()
        }
    }

    @ViewBuilder private func buttonView(vm: MultiSwapViewModel) -> some View {
        let (title, style, disabled, showProgress, preSwapStep, identifier) = buttonState(vm: vm)

        ThemeButton(text: title, spinner: showProgress, style: style) {
            if vm.tokenInWalletState == .notEnabled {
                focusedField = nil
                vm.enableTokenIn()
            } else if case .required = vm.spendStep {
                focusedField = nil
                presentSpendStep(vm: vm)
            } else {
                validatePreSwapSteps(preSwapStep, vm: vm)
            }
        }
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    /// the sell wallet's own step, such as shielding ZEC: its screen comes from the wallet's handler, not the provider
    private func presentSpendStep(vm: MultiSwapViewModel) {
        // no screen for the step in this host: nothing opens, quoting goes on and the step stays required, as after
        // a dismiss
        guard let handler = vm.spendStepHandler, SpendStepScreen.isAvailable(handler: handler) else {
            return
        }

        vm.stopAutoQuoting()

        Coordinator.shared.present { isPresented in
            SpendStepScreen.view(handler: handler, isPresented: isPresented) {
                vm.syncSpendStep()
            }
        } onDismiss: {
            resumeQuoting(vm: vm)
        }
    }

    private func validatePreSwapSteps(_ preSwapStep: MultiSwapPreSwapStep?, vm: MultiSwapViewModel) {
        vm.stopAutoQuoting()

        if let preSwapStep {
            if let currentQuote = vm.currentQuote,
               let tokenIn = vm.tokenIn,
               let tokenOut = vm.tokenOut,
               let amount = vm.amountIn
            {
                Coordinator.shared.present { isPresented in
                    currentQuote.provider.preSwapView(
                        step: preSwapStep,
                        tokenIn: tokenIn,
                        tokenOut: tokenOut,
                        amount: amount,
                        isPresented: isPresented
                    ) {
                        vm.syncQuotes()
                    }

                } onDismiss: {
                    resumeQuoting(vm: vm)
                }
            }
        } else {
            validateAndProceed(vm: vm)
        }
    }

    private func validateAndProceed(vm: MultiSwapViewModel) {
        vm.validateAndProceed(
            onSuccess: { quote in showSwap(vm: vm, quote: quote) },
            onRiskDetected: { result, quote in showRiskBottomSheet(result, vm: vm, quote: quote) },
            onDiscarded: {
                // the inputs changed during the check: nothing opens, so quoting resumes here, unless the
                // Routes screen is open, whose dismissal resumes it
                guard !routesPresented else {
                    return
                }

                resumeQuoting(vm: vm)
            }
        )
    }

    /// One row: the route score with its dropdown opens the Routes screen, the rate flips its direction
    private func quoteList(quote: MultiSwapViewModel.Quote, vm: MultiSwapViewModel) -> some View {
        Cell(
            style: .secondary,
            middle: {
                HStack(spacing: .margin8) {
                    if let type = quote.venue.type {
                        MultiSwapQuotesView.view(type: type, iconFirst: true, spacing: .margin6)
                    } else {
                        ThemeText("swap.route".localized, style: .subheadSB, colorStyle: .primary)
                    }

                    ThemeImage("arrow_s_down", size: .iconSize20, colorStyle: .primary)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    vm.stopAutoQuoting()

                    showSelectProvider(vm: vm)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier(TestTags.swapRoute)
            },
            right: {
                if let price = vm.price {
                    VStack(alignment: .trailing, spacing: 3) {
                        ThemeText(price, style: .subheadSB, colorStyle: .primary)
                            .multilineTextAlignment(.trailing)
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                            .id(price)
                            .transition(.opacity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                vm.flipPrice()
                            }
                            .accessibilityIdentifier(TestTags.swapPrice)
                    }
                    .animation(.easeInOut(duration: 0.15), value: price)
                }
            }
        )
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(TestTags.swapProvider)
    }

    /// `quote` is the quote the AML precheck validated: the confirmation opens on exactly that route, even
    /// when an auto-refresh replaced `currentQuote` while the check was running.
    private func showSwap(vm: MultiSwapViewModel, quote: MultiSwapViewModel.Quote) {
        vm.confirmationQuote = quote
        proceedToConfirmation(vm: vm)
    }

    /// tokenOut the account can't hold: ask for the external delivery address first,
    /// then open the confirmation with it
    private func proceedToConfirmation(vm: MultiSwapViewModel) {
        focusedField = nil

        // the split swap's recipients are always entered on the Recipients screen
        if vm is SplitSwapViewModel {
            splitRecipientsPresented = true
            return
        }

        guard vm.externalRecipientRequired, let tokenOut = vm.tokenOut else {
            sendPresented = true
            return
        }

        // A ZEC recipient follows the rule of the route the confirmation opens on: its kind after the
        // OP_RETURN memo guard, and whether it takes a transparent address. So an address the preview
        // would refuse is refused here. `confirmationQuote` is set by `showSwap` before this runs.
        let zcashRecipientRule = vm.tokenIn.flatMap { tokenIn in
            vm.confirmationQuote.flatMap { item in
                USwapMultiSwapProvider.zcashRecipientRule(quote: item.quote, tokenIn: tokenIn, tokenOut: tokenOut)
            }
        }

        Coordinator.shared.present { isPresented in
            MultiSwapExternalRecipientView(
                token: tokenOut,
                initialAddress: vm.externalRecipient,
                zcashRecipientRule: zcashRecipientRule,
                isPresented: isPresented
            ) { address in
                vm.setExternalRecipient(address: address)

                DispatchQueue.main.async {
                    sendPresented = true
                }
            }
        } onDismiss: {
            resumeQuoting(vm: vm)
        }
    }

    private func showRiskBottomSheet(_ result: MultiSwapViewModel.AmlRiskResult, vm: MultiSwapViewModel, quote: MultiSwapViewModel.Quote) {
        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(
                items: [
                    .title(icon: result.icon, title: result.title),
                    .subhead2(text: result.description),
                    .buttonGroup(.init(buttons: [
                        .init(style: .secondary, title: result.buttonTitle) {
                            isPresented.wrappedValue = false

                            onTapResult(result, vm: vm, quote: quote)
                        },
                    ])),
                ]
            )
        } onDismiss: {
            // the retry button starts a new check before the sheet finishes closing: quoting stays stopped
            // while it runs, as on the first tap, so a refresh can't replace the quote it checks. Its outcome
            // resumes quoting: the next sheet's dismissal, or the return from the confirmation (`onAppear`)
            guard !vm.validatingProvider else {
                return
            }

            resumeQuoting(vm: vm)
        }
    }

    private func onTapResult(_ result: MultiSwapViewModel.AmlRiskResult, vm: MultiSwapViewModel, quote: MultiSwapViewModel.Quote) {
        switch result {
        case .dirty, .inconclusive: showSelectProvider(vm: vm)
        case .unprocessed: showSwap(vm: vm, quote: quote)
        case .networkError: validateAndProceed(vm: vm)
        }
    }

    private func showSelectProvider(vm: MultiSwapViewModel) {
        routesPresented = true

        DispatchQueue.main.async {
            Coordinator.shared.present { isPresented in
                MultiSwapQuotesView(viewModel: vm, isPresented: isPresented)
            } onDismiss: {
                routesPresented = false
                resumeQuoting(vm: vm)
            }
        }
    }

    private func buttonState(vm: MultiSwapViewModel) -> (String, ThemeButton.Style, Bool, Bool, MultiSwapPreSwapStep?, String) {
        let title: String
        var style: ThemeButton.Style = .primary
        var disabled = true
        var showProgress = false
        var preSwapStep: MultiSwapPreSwapStep?
        var identifier = TestTags.swapNext

        if vm.validatingProvider {
            title = "swap.proceed_button".localized
            showProgress = true
        } else if vm.tokenInWalletState == .notEnabled, let tokenIn = vm.tokenIn {
            title = "swap.enable_coin".localized(tokenIn.coin.code)
            style = .secondary
            disabled = false
        } else if vm.tokenInWalletState == .syncing {
            title = "balance.syncing".localized
            showProgress = true
        } else if vm.quoting {
            title = "swap.quoting".localized
            showProgress = true
        } else if vm.tokenIn == nil {
            title = "swap.select_token_in".localized
        } else if vm.tokenOut == nil {
            title = "swap.select_token_out".localized
        } else if vm.validProviders.isEmpty {
            title = "swap.no_providers".localized
            identifier = TestTags.swapError
        } else if vm.amountIn == nil {
            title = "swap.enter_amount".localized
        } else if vm.currentQuote == nil {
            title = "swap.no_quotes".localized
            identifier = TestTags.swapError
        } else if vm.adapterState == nil {
            title = "swap.token_not_enabled".localized
            identifier = TestTags.swapError
        } else if let adapterState = vm.adapterState, !vm.spendMode.spendAllowed(state: adapterState) {
            title = "swap.token_not_synced".localized
            identifier = TestTags.swapError
        } else if let spendStep = vm.spendStep {
            // asked before the balance check: the step covers the amounts between spendable and available
            switch spendStep {
            case let .required(stepTitle):
                title = stepTitle
                style = .secondary
                disabled = false
            case let .pending(stepTitle, _):
                title = stepTitle
                style = .secondary
                showProgress = true
            }
        } else if let availableBalance = vm.availableBalance, let amountIn = vm.amountIn, amountIn > availableBalance {
            title = "swap.insufficient_balance".localized
            identifier = TestTags.swapError
        } else if let currentQuote = vm.currentQuote, let state = currentQuote.quote.customButtonState {
            title = state.title
            style = state.style
            disabled = state.disabled
            showProgress = state.showProgress
            preSwapStep = state.preSwapStep
            identifier = state.identifier
        } else {
            title = vm is SplitSwapViewModel ? "send.next_button".localized : "swap.proceed_button".localized
            disabled = false
        }

        return (title, style, disabled, showProgress, preSwapStep, identifier)
    }
}

extension MultiSwapView {
    /// Carries its tab: the outgoing tab stays briefly in the hierarchy after a switch (see FolderTabContentView), and
    /// its fields must never match a focus meant for the shown tab
    enum FocusField: Hashable {
        case amount(MultiSwapTab)
        case fiat(MultiSwapTab)
    }
}

enum MultiSwapTab {
    case standard
    case privateSwap
    case crossPay

    var title: String {
        switch self {
        case .standard: return "swap.tab.standard".localized
        case .privateSwap: return "swap.tab.private".localized
        case .crossPay: return "swap.tab.cross_pay".localized
        }
    }

    var icon: String? {
        switch self {
        case .standard: return nil
        case .privateSwap: return "split_filled"
        case .crossPay: return "cross_filled"
        }
    }

    var identifier: String {
        switch self {
        case .standard: return TestTags.swapTabStandard
        case .privateSwap: return TestTags.swapTabSplit
        case .crossPay: return TestTags.swapTabCrossPay
        }
    }
}

struct MultiSwapSendDestinationView: View {
    @ObservedObject var viewModel: MultiSwapViewModel
    let onFinish: () -> Void

    var body: some View {
        if let tokenIn = viewModel.tokenIn,
           let tokenOut = viewModel.tokenOut,
           let amountIn = viewModel.amountIn,
           let quote = viewModel.confirmationQuote
        {
            MultiSwapSendView(
                tokenIn: tokenIn,
                tokenOut: tokenOut,
                amountIn: amountIn,
                provider: quote.provider,
                multiSwapQuote: quote.quote,
                recipientHolder: viewModel.externalRecipientHolder,
                onFinish: onFinish
            )
        }
    }
}
