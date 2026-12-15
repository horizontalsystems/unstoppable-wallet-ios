import Combine
import Foundation
import MarketKit

public class AddressViewModel: ObservableObject {
    let token: Token
    let destination: Destination
    let initialAddress: String
    let securityCheckViewModel: AddressSecurityCheckViewModel
    private var cancellables = Set<AnyCancellable>()
    private var walletsTask: Task<Void, Never>?
    private var walletsRequested = false
    /// The addresses last sent to on the token's network, newest first, read once when the page opens
    private let recentAddresses: [String]

    var isSwapRecipient: Bool {
        destination.isSwap
    }

    @Published public var address: String = ""
    @Published public var addressResult: AddressInput.Result = .idle {
        didSet {
            syncAddressState()
        }
    }

    @Published public private(set) var state: State = .empty

    @Published private(set) var contacts: [Contact] = []
    @Published private(set) var wallets: [OtherWalletAddresses.Item] = [] {
        didSet {
            syncRecents()
        }
    }

    @Published private(set) var recents: [RecentAddresses.Item] = []

    public convenience init(token: Token, destination: AddressViewModel.Destination, address: String?) {
        self.init(token: token, destination: destination, address: address, zcashRule: nil)
    }

    /// `zcashRule` is the Zcash recipient rule of a swap route: only the recent addresses it takes are offered
    init(token: Token, destination: AddressViewModel.Destination, address: String?, zcashRule: OtherWalletAddresses.ZcashRecipientRule?) {
        self.token = token
        self.destination = destination
        initialAddress = address ?? ""
        securityCheckViewModel = AddressSecurityCheckViewModel(token: token)
        recentAddresses = Core.shared.recentAddressManager.addresses(blockchainType: token.blockchainType)
            .filter { token.blockchainType != .zcash || OtherWalletAddresses.accepts($0, rule: zcashRule) }

        defer {
            if let address {
                self.address = address
            }
        }

        syncContacts()

        Core.shared.contactManager.statePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncContacts()
            }
            .store(in: &cancellables)

        // sent on a rename, a deletion and a passcode level change (a duress unlock hides wallets): the shown wallets,
        // and the Recents labels taken from them, follow
        Core.shared.accountManager.accountsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] accounts in
                guard let self else {
                    return
                }

                wallets = Self.current(items: wallets, accounts: accounts)
            }
            .store(in: &cancellables)

        securityCheckViewModel.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] checkState in
                self?.syncFromCheckState(checkState)
            }
            .store(in: &cancellables)
    }

    deinit {
        walletsTask?.cancel()
    }

    private func syncContacts() {
        let blockchainUid = token.blockchainType.uid

        contacts = Core.shared.contactManager.contacts(blockchainUid: blockchainUid)
            .compactMap { contact -> Contact? in
                guard let address = contact.address(blockchainUid: blockchainUid) else {
                    return nil
                }

                return Contact(uid: contact.uid, name: contact.name, address: address.address)
            }
            .sorted { $0.name ?? "" < $1.name ?? "" }

        syncRecents()
    }

    /// Resolved wallets as the accounts are now: a deleted or hidden wallet is dropped, and a renamed one takes its
    /// current name and place. Applied when the resolution ends, for changes made while it ran, and on every later
    /// change of the accounts. It never adds a wallet: one shown again is offered when the page next opens
    private static func current(items: [OtherWalletAddresses.Item], accounts: [Account]) -> [OtherWalletAddresses.Item] {
        let names = Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })

        let candidates: [(accountId: String, name: String, address: String?)] = items.compactMap { item in
            guard let name = names[item.accountId] else {
                return nil
            }

            return (accountId: item.accountId, name: name, address: item.address)
        }

        return OtherWalletAddresses.items(candidates: candidates, excluding: nil)
    }

    private func syncRecents() {
        recents = RecentAddresses.items(
            addresses: recentAddresses,
            contacts: contacts.map { (name: $0.name, address: $0.address) },
            wallets: wallets.map { (name: $0.name, address: $0.address) }
        )
    }

    /// The sender's own address on a send; a swap output may go to any address
    private var sendFromAddress: String? {
        guard case let .send(fromAddress) = destination else {
            return nil
        }

        return fromAddress
    }

    /// `Recents` exists only when there are recent addresses (none while the setting is off), `Wallets` only when another
    /// wallet has an address for the coin; `Contacts` always
    var tabs: [Tab] {
        (recents.isEmpty ? [] : [.recents]) + [.contacts] + (wallets.isEmpty ? [] : [.wallets])
    }

    /// The tab shown until the user picks one
    var defaultTab: Tab {
        recents.isEmpty ? .contacts : .recents
    }

    private func syncAddressState() {
        switch addressResult {
        case .idle:
            state = .empty
            securityCheckViewModel.check(address: nil)
        case .loading:
            state = .checking
            securityCheckViewModel.check(address: nil)
        case let .invalid(failure):
            state = .invalid(Self.caution(failure: failure))
            securityCheckViewModel.check(address: nil)
        case let .valid(success):
            if isOwnAddress(success.address) {
                state = .invalid(CautionNew(
                    title: "send.address.invalid_address".localized,
                    text: "send.address_error.own_address".localized(token.coin.code),
                    type: .error
                ))
                securityCheckViewModel.check(address: nil)
            } else {
                // at once, not on the check's next main-queue hop: until then the state of a previous address,
                // possibly `.valid`, would stay in place for this one
                state = .checking
                securityCheckViewModel.check(address: success.address)
            }
        }
    }

    private func isOwnAddress(_ address: Address) -> Bool {
        guard case let .send(fromAddress) = destination else {
            return false
        }

        return fromAddress == address.raw && !token.sendToSelfAllowed
    }

    /// The address the security check runs for: the current valid result, unless it is refused as the sender's own
    private var checkedAddress: Address? {
        guard case let .valid(success) = addressResult, !isOwnAddress(success.address) else {
            return nil
        }

        return success.address
    }

    /// A parser's own reason for refusing a well-formed address (a swap route that pays only one address
    /// type, a send to self) is shown under the title; the chain's generic validation failure carries none.
    private static func caution(failure: AddressInput.Failure) -> CautionNew? {
        guard case let AddressParserChain.ParserError.fetchError(error) = failure.error,
              let description = (error as? LocalizedError)?.errorDescription
        else {
            return nil
        }

        return CautionNew(title: "send.address.invalid_address".localized, text: description, type: .error)
    }

    /// Starts resolving the other wallets' addresses for the coin, once. The inputs live on the view side (the parser
    /// filter is in the SwiftUI environment), so the view calls this on appear rather than `init`
    func loadWallets(purpose: OtherWalletAddresses.Purpose, zcashRule: OtherWalletAddresses.ZcashRecipientRule?, parserFilter: AddressParserFactory.ParserFilter?) {
        guard !walletsRequested else {
            return
        }
        walletsRequested = true

        let activeAccountId = Core.shared.accountManager.activeAccount?.id
        let accounts = Core.shared.accountManager.accounts
            .filter { $0.id != activeAccountId }
            .map { (account: $0, name: $0.name) }

        guard !accounts.isEmpty else {
            return
        }

        let token = token
        let fromAddress = sendFromAddress

        // The task holds the view model weakly and runs on the main actor; `OtherWalletAddresses.items` is a
        // nonisolated async function, so the resolution itself runs off the main thread, and cancelling this task
        // (in `deinit`) reaches it between wallets. The results are published only after the hop back
        walletsTask = Task(priority: .userInitiated) { @MainActor [weak self] in
            let items = await OtherWalletAddresses.items(
                token: token,
                accounts: accounts,
                fromAddress: fromAddress,
                purpose: purpose,
                zcashRule: zcashRule,
                parserFilter: parserFilter
            )

            guard let self, !Task.isCancelled else {
                return
            }

            applyWallets(items)
        }
    }

    /// Publishes the resolved wallets, re-matched against the current accounts (removed, hidden or renamed while they
    /// were resolved)
    @MainActor private func applyWallets(_ items: [OtherWalletAddresses.Item]) {
        wallets = Self.current(items: items, accounts: Core.shared.accountManager.accounts)
    }

    func addContact() {
        let blockchainType = token.blockchainType

        Coordinator.shared.present { isPresented in
            ContactBookContactView(mode: .new, isPresented: isPresented, initialBlockchainType: blockchainType)
        }
    }

    private func syncFromCheckState(_ checkState: AddressSecurityCheckViewModel.State) {
        switch checkState {
        case .idle:
            ()
        case .checking:
            // a check state arrives one main-queue hop late: it counts only while an address is being checked
            guard checkedAddress != nil else {
                return
            }

            state = .checking
        case let .completed(address, detectedTypes):
            // the result of a check for an earlier address must never mark the current one valid
            guard checkedAddress?.raw == address.raw else {
                return
            }

            state = .valid(resolvedAddress: ResolvedAddress(address: address.raw, issueTypes: detectedTypes))
        }
    }
}

public extension AddressViewModel {
    enum State: Equatable {
        case empty
        case invalid(CautionNew?)
        case checking
        case valid(resolvedAddress: ResolvedAddress)
    }

    enum Destination {
        case swap
        case send(fromAddress: String?)

        var isSwap: Bool {
            if case .swap = self { return true }
            return false
        }
    }

    internal enum Tab: String, Hashable {
        case recents
        case contacts
        case wallets
    }

    internal struct Contact: Identifiable {
        let uid: String
        let name: String?
        let address: String

        var id: String {
            uid
        }
    }
}
