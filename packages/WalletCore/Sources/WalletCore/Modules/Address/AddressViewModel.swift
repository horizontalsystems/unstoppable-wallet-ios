import Combine
import Foundation
import MarketKit

public class AddressViewModel: ObservableObject {
    let token: Token
    let destination: Destination
    let initialAddress: String
    private let securityCheckViewModel: AddressSecurityCheckViewModel
    private var cancellables = Set<AnyCancellable>()
    private var walletsTask: Task<Void, Never>?
    private var walletsRequested = false
    /// The addresses last sent to on the token's network, newest first, read once when the page opens
    private let recentAddresses: [String]

    var isSwapRecipient: Bool {
        destination.isSwap
    }

    @Published public var address: String = "" {
        didSet {
            guard address != oldValue else {
                return
            }

            // a new text: a pick that went on before no longer holds back the next one
            hasFinished = false

            // typed or pasted over a picked address that was still being parsed: it no longer goes on by itself
            if let pendingSelection, address != pendingSelection.address {
                self.pendingSelection = nil
            }
        }
    }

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

    /// The phishing check runs for the token and is switched on
    @Published private(set) var isCheckActive: Bool
    /// The phishing check's own outcome for the current address, nil while there is none
    @Published private(set) var checkOutcome: AddressSecurityCheckViewModel.CheckState?

    /// A picked row's address, waiting for its parse to go on
    private var pendingSelection: PendingSelection?
    /// The page has gone on (a pick or `Next`): further picks and `Next` are ignored until the page appears again or the
    /// text changes, so a second tap during the push or the dismissal does not go on twice
    private var hasFinished = false
    /// Every address (raw, lowercased, as the detector looks it up) whose latest successful check on the page flagged
    /// it: a later pick of one carries the flag even after other addresses were checked. Emptied when the check is switched off
    private var detectedRaws = Set<String>()
    /// Sent when a picked row's address has parsed as valid: the page goes on with it at once, before its check ends
    let selectionFinished = PassthroughSubject<ResolvedAddress, Never>()

    public convenience init(token: Token, destination: AddressViewModel.Destination, address: String?) {
        self.init(token: token, destination: destination, address: address, zcashRule: nil)
    }

    /// `zcashRule` is the Zcash recipient rule of a swap route: only the recent addresses it takes are offered
    init(token: Token, destination: AddressViewModel.Destination, address: String?, zcashRule: OtherWalletAddresses.ZcashRecipientRule?) {
        self.token = token
        self.destination = destination
        initialAddress = address ?? ""
        securityCheckViewModel = AddressSecurityCheckViewModel(token: token)
        isCheckActive = securityCheckViewModel.isActive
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

        securityCheckViewModel.$isActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isActive in
                self?.isCheckActive = isActive

                // a switched-off check never raises the alert from memory
                if !isActive {
                    self?.detectedRaws.removeAll()
                }
            }
            .store(in: &cancellables)

        securityCheckViewModel.$checkStates
            .map { $0[.phishing] }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] outcome in
                self?.checkOutcome = outcome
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
            // a pick is not dropped here: `.idle` may be a late result of the previous text (its parse found nothing),
            // and a change of the text already drops the pick
            state = .empty
            securityCheckViewModel.check(address: nil)
        case .loading:
            state = .checking
            securityCheckViewModel.check(address: nil)
        case let .invalid(failure):
            state = .invalid(Self.caution(failure: failure))
            securityCheckViewModel.check(address: nil)
            dropPendingSelection(parsedText: failure.text)
        case let .valid(success):
            if isOwnAddress(success.address) {
                state = .invalid(CautionNew(
                    title: "send.address.invalid_address".localized,
                    text: "send.address_error.own_address".localized(token.coin.code),
                    type: .error
                ))
                securityCheckViewModel.check(address: nil)
                dropPendingSelection(parsedText: success.text)
            } else {
                // read before the new check replaces the check view model's result
                let knownIssueTypes = knownIssueTypes(raw: success.address.raw)
                // at once, not on the check's next main-queue hop: until then the state of a previous address,
                // possibly `.valid`, would stay in place for this one
                state = .checking
                securityCheckViewModel.check(address: success.address)
                finishPendingSelection(success: success, parsedText: success.text, knownIssueTypes: knownIssueTypes)
            }
        }
    }

    /// Goes on with a picked row's address: at once when the field already holds it parsed, otherwise when its parse
    /// ends. `mustChangeAddress`: the page may not finish with its initial address
    func select(address: String, mustChangeAddress: Bool) {
        guard !hasFinished else {
            return
        }

        pendingSelection = PendingSelection(address: address, mustChangeAddress: mustChangeAddress)

        guard self.address == address else {
            self.address = address
            return
        }

        switch addressResult {
        case .idle:
            // the text parsed to nothing, and no other parse is coming for it
            pendingSelection = nil
        case .loading:
            ()
        case let .invalid(failure):
            dropPendingSelection(parsedText: failure.text)
        case let .valid(success):
            // the field's text is the parsed address itself also when the parse ran for a payment link that the field
            // then replaced by its address
            let parsedText = success.address.raw == address ? address : success.text

            if isOwnAddress(success.address) {
                dropPendingSelection(parsedText: parsedText)
            } else {
                finishPendingSelection(success: success, parsedText: parsedText, knownIssueTypes: knownIssueTypes(raw: success.address.raw))
            }
        }
    }

    /// Takes the page's one way on: false when it has already gone on (a pick, or `Next` tapped again during the push)
    func beginFinish() -> Bool {
        guard !hasFinished else {
            return false
        }

        hasFinished = true
        return true
    }

    /// Called when the page appears: a pick or `Next` may go on again
    func resetFinish() {
        hasFinished = false
    }

    /// The page may not finish with this address: it must change, and this is the initial one
    func isFinishBlocked(address: String, mustChangeAddress: Bool) -> Bool {
        mustChangeAddress && address.lowercased() == initialAddress.lowercased()
    }

    /// A result that refuses the picked text ends the pick; a result for another text leaves it waiting for its own
    private func dropPendingSelection(parsedText: String) {
        if pendingSelection?.address == parsedText {
            pendingSelection = nil
        }
    }

    /// The issue types a completed check found for this address, nil when none is known. The check view model's own
    /// result is read first, as the page's copy of it arrives one main-queue hop later; then the addresses flagged
    /// earlier on the page, while the check is on. Addresses compare case-insensitively, as the detector does
    private func knownIssueTypes(raw: String) -> [AddressSecurityIssueType]? {
        let key = raw.lowercased()

        // a failed check says nothing about the address, so an earlier flag stands
        if case let .completed(address, detectedTypes, hasFailed) = securityCheckViewModel.state, !hasFailed, address.raw.lowercased() == key {
            return detectedTypes
        }

        if securityCheckViewModel.isActive, detectedRaws.contains(key) {
            return [.phishing]
        }

        return nil
    }

    /// The picked address goes on without waiting for its check, which still runs and shows when the user comes back.
    /// A result already known for the same address goes with it
    private func finishPendingSelection(success: AddressInput.Success, parsedText: String, knownIssueTypes: [AddressSecurityIssueType]?) {
        guard let pendingSelection else {
            return
        }

        let isBlocked = isFinishBlocked(address: success.address.raw, mustChangeAddress: pendingSelection.mustChangeAddress)

        guard AddressRowSelection.finishes(pending: pendingSelection.address, parsedText: parsedText, isBlocked: isBlocked) else {
            // blocked: the pick of this text ends here. A result for another text: the pick keeps waiting for its own
            dropPendingSelection(parsedText: parsedText)
            return
        }

        self.pendingSelection = nil

        guard beginFinish() else {
            return
        }

        selectionFinished.send(ResolvedAddress(address: success.address.raw, issueTypes: knownIssueTypes ?? []))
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

        let accounts = OtherWalletAddresses.otherAccounts()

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
        case let .completed(address, detectedTypes, hasFailed):
            let key = address.raw.lowercased()

            if detectedTypes.contains(.phishing) {
                detectedRaws.insert(key)
            } else if !hasFailed {
                // the latest result counts: a recheck that found nothing (the address became a contact) ends the flag
                detectedRaws.remove(key)
            }

            // the result of a check for an earlier address must never mark the current one valid
            guard checkedAddress?.raw == address.raw else {
                return
            }

            // after a failed recheck the address keeps the flag an earlier check on the page gave it
            let issueTypes = detectedRaws.contains(key) ? [.phishing] : detectedTypes
            state = .valid(resolvedAddress: ResolvedAddress(address: address.raw, issueTypes: issueTypes))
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
            if case .swap = self {
                return true
            }
            return false
        }
    }

    internal struct PendingSelection {
        let address: String
        let mustChangeAddress: Bool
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
