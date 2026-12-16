import Combine
import Foundation

/// Owns the one send-settings handler shared by the Standard and Private tabs of PreSendView, plus the per-tab view
/// models. Everything is built in this one init, so the tabs share the same handler. The screen's host keeps the
/// instance, so the form's state survives tab switches and the trips back to Enter Address. A switch carries the
/// recipient and the amount over to the tab shown.
final class PreSendTabsViewModel: ObservableObject {
    private let wallet: Wallet
    private var cancellables = Set<AnyCancellable>()

    let handler: IPreSendHandler?
    /// The toolbar offers the handler's settings: worked out once, as the handler is fixed for the screen's life.
    let hasSettingsScreen: Bool
    let standard: PreSendViewModel
    let privateSend: PrivatePreSendViewModel

    @Published var currentTab: PreSendTab = .standard {
        didSet {
            if oldValue != currentTab {
                viewModel(for: currentTab).adoptInput(from: viewModel(for: oldValue))
            }
        }
    }

    @Published private(set) var tabs: [PreSendTab] = []
    @Published private(set) var settingsModified: Bool

    init(wallet: Wallet, predefinedAddress: ResolvedAddress?, amount: Decimal?, memo: String?, destinationTag: String?) {
        self.wallet = wallet

        let handler = SendHandlerFactory.preSendHandler(wallet: wallet, address: predefinedAddress)
        self.handler = handler
        hasSettingsScreen = handler.map { PreSendSettingsScreen.isAvailable(handler: $0) } ?? false
        let spendStepHandler = SpendStepHandlerFactory.handler(wallet: wallet, purpose: .send)

        standard = PreSendViewModel(wallet: wallet, handler: handler, spendStepHandler: spendStepHandler, predefinedAddress: predefinedAddress, amount: amount, memo: memo, destinationTag: destinationTag)
        privateSend = PrivatePreSendViewModel(wallet: wallet, handler: handler, spendStepHandler: spendStepHandler, service: Core.privateSendService, predefinedAddress: predefinedAddress, amount: amount)

        settingsModified = handler?.settingsModified ?? false

        handler?.settingsModifiedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.settingsModified = $0 }
            .store(in: &cancellables)

        privateSend.$isSupported
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTabs() }
            .store(in: &cancellables)

        syncTabs()
    }

    private func syncTabs() {
        tabs = [.standard] + (privateSend.isSupported ? [.privateSend] : [])

        if !tabs.contains(currentTab) {
            currentTab = .standard
        }
    }

    private func viewModel(for tab: PreSendTab) -> BasePreSendViewModel {
        switch tab {
        case .standard: return standard
        case .privateSend: return privateSend
        }
    }
}

extension PreSendTabsViewModel {
    var title: String {
        handler?.title(wallet.token.coin.code) ?? "send.send".localized
    }

    /// The recipient chosen again on Enter Address for a form kept across the trip back there: set on the tab shown;
    /// the other tab takes it over on a switch, under the usual rules
    func set(address: ResolvedAddress) {
        viewModel(for: currentTab).set(address: address)
    }

    /// Settings are shared, so a change made on any tab re-syncs every tab's send data.
    func syncSendData() {
        settingsModified = handler?.settingsModified ?? false
        standard.syncSendData()
        privateSend.syncSendData()
    }
}

enum PreSendTab: CaseIterable {
    case standard
    case privateSend

    var title: String {
        switch self {
        case .standard: return "send.tab.standard".localized
        case .privateSend: return "send.tab.private".localized
        }
    }

    var icon: String? {
        switch self {
        case .privateSend: return "private_send"
        default: return nil
        }
    }

    var identifier: String {
        switch self {
        case .standard: return TestTags.sendTab("standard")
        case .privateSend: return TestTags.sendTab("private")
        }
    }
}
