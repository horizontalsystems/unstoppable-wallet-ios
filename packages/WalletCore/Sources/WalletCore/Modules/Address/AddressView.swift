import Combine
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
    /// Changes of the recipient this page's address went to (the Send form's tab shown), to show in place of the field's
    /// text, as if entered: each is parsed and checked again. Skipped while the field is edited and when the field
    /// already resolves to it (see `apply(addressUpdate:)`)
    private let addressUpdates: AnyPublisher<String?, Never>?

    /// nil until the user picks a tab
    @State private var selectedTab: AddressViewModel.Tab?
    // The state shown while the typed text is being parsed: the last one before parsing began. Each keystroke parses
    // the text again and passes through `.loading`, which the view model reports as `.checking`; showing that would
    // swap the tabs, the caption and the button title on every character
    @State private var stateBeforeParsing: AddressViewModel.State
    private let onFinish: (ResolvedAddress?) -> Void

    @Environment(\.addressParserFilter) private var parserFilter

    @FocusState var isInputActive: Bool

    /// The screen's height as laid out with the keyboard's inset ignored. The keyboard does not change it
    @State private var keyboardFreeScreenHeight: CGFloat?
    /// Where the contacts placeholder's area sits in the screen: its top, and its distance from the screen's bottom (the
    /// button's container). The keyboard moves neither: it shrinks the screen and the area by the same amount
    @State private var placeholderAreaPlacement: PlaceholderAreaPlacement?

    /// The placeholder's area as it is with the keyboard down. Built only from values the keyboard does not change, so
    /// opening or closing the keyboard writes no state and leaves the placeholder's frame as it is
    private var placeholderHeight: CGFloat? {
        guard let placeholderAreaPlacement, let keyboardFreeScreenHeight else {
            return nil
        }

        return max(keyboardFreeScreenHeight - placeholderAreaPlacement.top - placeholderAreaPlacement.bottomInset, 0)
    }

    private var isFlagged: Bool {
        if case let .valid(resolvedAddress) = viewModel.state {
            return !resolvedAddress.issueTypes.isEmpty
        }

        return false
    }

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
        if let selectedTab, viewModel.tabs.contains(selectedTab) {
            return selectedTab
        }

        return viewModel.defaultTab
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
        addressUpdates: AnyPublisher<String?, Never>? = nil,
        onFinish: @escaping (ResolvedAddress?) -> Void
    ) {
        _viewModel = StateObject(wrappedValue: AddressViewModel(token: token, destination: destination, address: address, zcashRule: zcashRecipientRule))
        _stateBeforeParsing = State(initialValue: (address ?? "").isEmpty ? .empty : .checking)
        self.buttonTitle = buttonTitle
        self.mustChangeAddress = mustChangeAddress
        self.allowRemoval = allowRemoval
        self.walletsPurpose = walletsPurpose
        self.zcashRecipientRule = zcashRecipientRule
        self.addressUpdates = addressUpdates
        self.onFinish = onFinish
    }

    var body: some View {
        BottomGradientWrapper(gradientColor: .themeLawrence) {
            VStack(spacing: 0) {
                inputSection
                lowerSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    // the lower area moves as one unit with the input's animated bottom edge: content swapped in
                    // while the error caption comes or goes is laid out relative to it instead of at its final place
                    .geometryGroup()
            }
            // the error caption under the input appears and goes with an animation, and what is below follows it
            .animation(AddressViewNew.resizeAnimation, value: isInvalid)
            // fills the area above the button in every state, an empty lower area included: the input stays at the top
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // a tap anywhere outside a control closes the keyboard; rows, tabs and buttons keep their own taps
            .contentShape(Rectangle())
            .onTapGesture {
                dismissKeyboard()
            }
            .onChange(of: viewModel.state) {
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
                    // the field leaves editing with the page: an update of the recipient made after this (another tab
                    // of the Send form) is then shown on the way back, not taken for the user's typing
                    isInputActive = false
                    onFinish(resolvedAddress)
                default: ()
                }
            }
            .disabled(disabled)
            .accessibilityIdentifier(TestTags.enterAddressSubmit)
        }
        .background(Color.themeLawrence.ignoresSafeArea(edges: .bottom))
        // the frame the contacts placeholder's area is measured in
        .coordinateSpace(Self.screenSpace)
        // the wrapper's bottom borders the keyboard: its height with the keyboard's inset ignored, for the placeholder.
        // A background and a geometry read do not size the screen, so the button still rises with the keyboard
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    keyboardFreeScreenHeight = height
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .onAppear {
            viewModel.loadWallets(purpose: walletsPurpose, zcashRule: zcashRecipientRule, parserFilter: parserFilter)
        }
        .onReceive(addressUpdates ?? Empty().eraseToAnyPublisher()) { address in
            apply(addressUpdate: address)
        }
    }

    /// The field follows the recipient, except:
    /// - while the user edits the field: the typed entry wins and stays, as `Next` sets it on the form anyway;
    /// - when the field's checked result is already that address: what the user entered (a name, a contact, a payment
    ///   link) stays as entered, as it is what the recipient came from.
    /// Otherwise it replaces what the field holds, a half-typed entry included, through the same parse and check.
    private func apply(addressUpdate address: String?) {
        guard !isInputActive else {
            return
        }

        if let address, case let .valid(resolvedAddress) = viewModel.state, !isParsing, resolvedAddress.address == address {
            return
        }

        let text = address ?? ""

        if viewModel.address != text {
            viewModel.address = text
        }
    }

    private var inputSection: some View {
        AddressViewNew(
            initial: .init(blockchainType: viewModel.token.blockchainType),
            text: $viewModel.address,
            result: $viewModel.addressResult,
            parserFilter: parserFilter,
            isSwapRecipient: viewModel.isSwapRecipient,
            isInvalid: isInvalid,
            isFlagged: isFlagged,
            errorDescription: errorText,
            errorIdentifier: TestTags.enterAddressError,
            identifier: TestTags.enterAddressInput,
            buttonIdentifiers: .init(
                scan: TestTags.enterAddressScan,
                paste: TestTags.enterAddressPaste,
                clear: TestTags.enterAddressClear
            ),
            isFocused: $isInputActive,
            onShortcut: {
                dismissKeyboard()
            }
        )
        .padding(EdgeInsets(top: .margin16, leading: .margin16, bottom: .margin24, trailing: .margin16))
        .background(Color.themeTyler)
    }

    @ViewBuilder private var lowerSection: some View {
        switch presentedState {
        case .empty, .invalid:
            // Recents and contacts need no lookup, so they show at once. `Wallets`, always the last tab and never the
            // default, joins on the right when the other wallets' addresses arrive: the current tab, its content, its
            // scroll position and a touch in progress stay as they are
            VStack(spacing: 0) {
                FolderTabHeaderView(items: viewModel.tabs, currentItem: Binding(get: { currentTab }, set: { selectedTab = $0 })) { tab in
                    FolderTabHeaderView.Tab(
                        title: title(tab: tab),
                        accessibilityIdentifier: TestTags.enterAddressTab(tab.rawValue)
                    )
                }
                // a new tab set is a new header: the tabs shifting their indices are not played as a selection change
                .id(viewModel.tabs)

                FolderTabContentView(items: viewModel.tabs, currentItem: currentTab) { tab in
                    switch tab {
                    case .recents: recentsList
                    case .contacts: contactsList
                    case .wallets: walletsList
                    }
                }
            }
            .transition(.identity)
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

    private func title(tab: AddressViewModel.Tab) -> String {
        switch tab {
        case .recents: return "send.address.recents".localized
        case .contacts: return "send.address.contacts".localized
        case .wallets: return "send.address.wallets".localized
        }
    }

    private var recentsList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(viewModel.recents.enumerated()), id: \.element.id) { index, item in
                    let identifier = TestTags.enterAddressRecent(index)

                    switch item.kind {
                    case .contact:
                        row(icon: "user_filled", title: item.name, address: item.address, identifier: identifier)
                    case .wallet:
                        row(icon: "wallet_filled", title: item.name, address: item.address, identifier: identifier)
                    case .address:
                        addressRow(address: item.address, identifier: identifier)
                    }

                    HorizontalDivider()
                }
            }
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
            Color.clear
                .onGeometryChange(for: PlaceholderAreaPlacement?.self) { proxy in
                    guard let screen = proxy.bounds(of: Self.screenSpace) else {
                        return nil
                    }

                    let frame = proxy.frame(in: Self.screenSpace)
                    return PlaceholderAreaPlacement(top: frame.minY, bottomInset: screen.height - frame.maxY)
                } action: { placement in
                    placeholderAreaPlacement = placement
                }
                .overlay(alignment: .top) {
                    // laid out in the area's keyboard-down height, so the keyboard shrinking the area does not move it
                    PlaceholderViewNew(icon: "user", subtitle: "send.address.no_saved_addresses".localized) {
                        ThemeButton(text: "button.add".localized, icon: "plus", style: .secondary, mode: .transparent, size: .small) {
                            viewModel.addContact()
                        }
                        .accessibilityIdentifier(TestTags.enterAddressAddContact)
                    }
                    .frame(height: placeholderHeight)
                    // resolved as one unit: an animated change of the area around it never interpolates the position the
                    // placeholder computes from its own size
                    .geometryGroup()
                }
                // what lies below the area while the keyboard is up is neither drawn nor tappable
                .clipped()
                .contentShape(Rectangle())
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
                    MultiText(title: title, subtitle: address.shortened, titleLineLimit: 2)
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

    /// A recent address that is neither a contact's nor a wallet's: shown in full, on at most two lines
    private func addressRow(address: String, identifier: String) -> some View {
        Cell(
            left: {
                // its own colors, a light and a dark circle, not tinted as an icon
                ThemeImage(ComponentImage(image: "placeholder_circle", contentMode: .fit), size: .iconSize32)
            },
            middle: {
                ThemeText(address, style: .headline2)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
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

extension AddressView {
    private static let screenSpace = NamedCoordinateSpace.named("address_view_screen")

    private struct PlaceholderAreaPlacement: Equatable {
        let top: CGFloat
        let bottomInset: CGFloat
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
