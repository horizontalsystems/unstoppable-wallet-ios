import MarketKit
import SwiftUI
import UIKit

struct AddressView: View {
    @StateObject var viewModel: AddressViewModel
    private let buttonTitle: String
    private let mustChangeAddress: Bool
    // false: applying an emptied field may not clear the initial address — used where a
    // recipient is mandatory (external swap delivery) and there is no fallback address
    private let allowRemoval: Bool
    private let walletsPurpose: OtherWalletAddresses.Purpose
    private let zcashRecipientRule: OtherWalletAddresses.ZcashRecipientRule?
    @State private var foregroundColor: Color = .themeLeah
    // nil until the user picks a tab: the first tab (`Wallets` when present) is then the current one
    @State private var selectedTab: AddressViewModel.Tab?
    // The state shown while the typed text is being parsed: the last one before parsing began. Each keystroke parses
    // the text again and passes through `.loading`, which the view model reports as `.checking`; showing that would
    // swap the tabs, the caption and the button title on every character
    @State private var stateBeforeParsing: AddressViewModel.State
    private let onFinish: (ResolvedAddress?) -> Void

    @Environment(\.addressParserFilter) private var parserFilter

    @FocusState var isInputActive: Bool

    private var isParsing: Bool {
        viewModel.addressResult.isLoading
    }

    /// What the page shows: the view model's state, except while the text is parsed, when the previous state stays
    private var presentedState: AddressViewModel.State {
        guard isParsing else {
            return viewModel.state
        }

        switch stateBeforeParsing {
        case .empty, .invalid, .checking: return stateBeforeParsing
        case .valid: return .checking
        }
    }

    private var isInvalid: Bool {
        if case .invalid = presentedState {
            return true
        }

        return false
    }

    private var errorText: String? {
        guard case let .invalid(caution) = presentedState else {
            return nil
        }

        return caution?.text ?? "send.address.invalid_address".localized
    }

    private var currentTab: AddressViewModel.Tab {
        let tabs = viewModel.tabs

        if let selectedTab, tabs.contains(selectedTab) {
            return selectedTab
        }

        return tabs.first ?? .contacts
    }

    init(
        token: Token,
        buttonTitle: String,
        destination: AddressViewModel.Destination,
        address: String? = nil,
        mustChangeAddress: Bool = false,
        allowRemoval: Bool = true,
        walletsPurpose: OtherWalletAddresses.Purpose = .swap,
        zcashRecipientRule: OtherWalletAddresses.ZcashRecipientRule? = nil,
        onFinish: @escaping (ResolvedAddress?) -> Void
    ) {
        _viewModel = StateObject(wrappedValue: AddressViewModel(token: token, destination: destination, address: address))
        _stateBeforeParsing = State(initialValue: (address ?? "").isEmpty ? .empty : .checking)
        self.buttonTitle = buttonTitle
        self.mustChangeAddress = mustChangeAddress
        self.allowRemoval = allowRemoval
        self.walletsPurpose = walletsPurpose
        self.zcashRecipientRule = zcashRecipientRule
        self.onFinish = onFinish
    }

    var body: some View {
        BottomGradientWrapper(gradientColor: .themeLawrence) {
            VStack(spacing: 0) {
                inputSection
                lowerSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    // the lower area moves as one unit with the input's animated bottom edge: content swapped in
                    // while the input resizes is laid out relative to it instead of at its final place
                    .geometryGroup()
            }
            // the caption under the input appears and goes with the same motion as the input's height, and what is
            // below follows it
            .animation(AddressViewNew.resizeAnimation, value: isInvalid)
            // fills the area above the button in every state, an empty lower area included: the input stays at the top
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // a tap anywhere outside a control closes the keyboard; rows, tabs and buttons keep their own taps
            .contentShape(Rectangle())
            .onTapGesture {
                dismissKeyboard()
            }
            .onChange(of: viewModel.state) { _, state in
                if case let .valid(resolvedAddress) = state, !resolvedAddress.issueTypes.isEmpty {
                    foregroundColor = .themeLucian
                } else {
                    foregroundColor = .themeLeah
                }

                syncStateBeforeParsing()
            }
            .onChange(of: viewModel.addressResult) {
                syncStateBeforeParsing()
            }
        } bottomContent: {
            let (title, disabled) = buttonState()

            ThemeButton(text: title) {
                switch viewModel.state {
                case .empty:
                    if !viewModel.initialAddress.isEmpty, allowRemoval {
                        onFinish(nil)
                    }
                case let .valid(resolvedAddress):
                    onFinish(resolvedAddress)
                default: ()
                }
            }
            .disabled(disabled)
            .accessibilityIdentifier(TestTags.enterAddressSubmit)
        }
        .background(Color.themeLawrence.ignoresSafeArea(edges: .bottom))
        .onAppear {
            viewModel.loadWallets(purpose: walletsPurpose, zcashRule: zcashRecipientRule, parserFilter: parserFilter)
        }
    }

    private var inputSection: some View {
        AddressViewNew(
            initial: .init(blockchainType: viewModel.token.blockchainType),
            text: $viewModel.address,
            result: $viewModel.addressResult,
            parserFilter: parserFilter,
            isInvalid: isInvalid,
            errorDescription: errorText,
            errorIdentifier: TestTags.enterAddressError,
            foregroundColor: $foregroundColor,
            identifier: TestTags.enterAddressInput,
            buttonIdentifiers: .init(
                scan: TestTags.enterAddressScan,
                paste: TestTags.enterAddressPaste,
                clear: TestTags.enterAddressClear
            ),
            onShortcut: {
                dismissKeyboard()
            }
        )
        .focused($isInputActive)
        .padding(EdgeInsets(top: .margin16, leading: .margin16, bottom: .margin24, trailing: .margin16))
        .background(Color.themeTyler)
    }

    @ViewBuilder private var lowerSection: some View {
        switch presentedState {
        case .empty, .invalid:
            // empty until the other wallets are resolved, so the tab set does not change under the user
            if viewModel.walletsLoaded {
                VStack(spacing: 0) {
                    FolderTabHeaderView(items: viewModel.tabs, currentItem: Binding(get: { currentTab }, set: { selectedTab = $0 })) { tab in
                        FolderTabHeaderView.Tab(
                            title: tab == .wallets ? "send.address.wallets".localized : "send.address.contacts".localized,
                            accessibilityIdentifier: TestTags.enterAddressTab(tab.rawValue)
                        )
                    }

                    FolderTabContentView(items: viewModel.tabs, currentItem: currentTab) { tab in
                        switch tab {
                        case .wallets: walletsList
                        case .contacts: contactsList
                        }
                    }
                }
                .transition(.identity)
            }
        case .checking, .valid:
            ScrollView {
                VStack(spacing: 0) {
                    AddressSecurityCheckView(viewModel: viewModel.securityCheckViewModel)
                }
                .padding(EdgeInsets(top: .margin8, leading: .margin16, bottom: .margin16, trailing: .margin16))
            }
            .transition(.identity)
        }
    }

    private var walletsList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(viewModel.wallets.enumerated()), id: \.element.id) { index, item in
                    row(icon: "wallet_filled", title: item.name, address: item.address, identifier: TestTags.enterAddressWallet(index))
                    HorizontalDivider()
                }
            }
        }
    }

    @ViewBuilder private var contactsList: some View {
        if viewModel.contacts.isEmpty {
            PlaceholderViewNew(icon: "user", subtitle: "send.address.no_saved_addresses".localized) {
                ThemeButton(text: "button.add".localized, icon: "plus", style: .secondary, mode: .transparent, size: .small) {
                    viewModel.addContact()
                }
                .accessibilityIdentifier(TestTags.enterAddressAddContact)
            }
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.contacts.enumerated()), id: \.element.id) { index, contact in
                        row(icon: "user_filled", title: contact.name, address: contact.address, identifier: TestTags.enterAddressContact(index))
                        HorizontalDivider()
                    }
                }
            }
        }
    }

    private func row(icon: String, title: String?, address: String, identifier: String) -> some View {
        Cell(
            left: {
                ThemeImage(icon, size: .iconSize32)
            },
            middle: {
                if let title {
                    MultiText(title: title, subtitle: address.shortened)
                } else {
                    ThemeText(address.shortened, style: .headline2)
                }
            },
            action: {
                dismissKeyboard()
                viewModel.address = address
            }
        )
        .accessibilityIdentifier(identifier)
    }

    private func dismissKeyboard() {
        isInputActive = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func syncStateBeforeParsing() {
        if !isParsing {
            stateBeforeParsing = viewModel.state
        }
    }

    private func buttonState() -> (String, Bool) {
        switch presentedState {
        case .empty:
            return (buttonTitle, isParsing || viewModel.initialAddress.isEmpty || !allowRemoval)
        case .invalid:
            return ("send.address.invalid_address".localized, true)
        case .checking:
            return (buttonTitle, true)
        case let .valid(resolvedAddress):
            return (buttonTitle, mustChangeAddress && resolvedAddress.address.lowercased() == viewModel.initialAddress.lowercased())
        }
    }
}

private struct AddressParserFilterKey: EnvironmentKey {
    static let defaultValue: AddressParserFactory.ParserFilter? = nil
}

extension EnvironmentValues {
    var addressParserFilter: AddressParserFactory.ParserFilter? {
        get { self[AddressParserFilterKey.self] }
        set { self[AddressParserFilterKey.self] = newValue }
    }
}
