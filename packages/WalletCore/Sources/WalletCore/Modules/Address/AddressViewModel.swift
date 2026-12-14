import Combine
import Foundation
import MarketKit

public class AddressViewModel: ObservableObject {
    private let recentlySentManager = Core.shared.recentlySentManager

    let token: Token
    let destination: Destination

    var isSwapRecipient: Bool {
        destination.isSwap
    }
    let initialAddress: String
    let contacts: [Contact]
    let recentContact: Contact?
    let securityCheckViewModel: AddressSecurityCheckViewModel
    private var cancellables = Set<AnyCancellable>()

    @Published public var address: String = ""
    @Published public var addressResult: AddressInput.Result = .idle {
        didSet {
            syncAddressState()
        }
    }

    @Published public private(set) var state: State = .empty

    public init(token: Token, destination: AddressViewModel.Destination, address: String?) {
        self.token = token
        self.destination = destination
        initialAddress = address ?? ""
        securityCheckViewModel = AddressSecurityCheckViewModel(token: token)

        let contacts = Core.shared.contactManager.contacts(blockchainUid: token.blockchainType.uid)
            .compactMap { contact -> Contact? in
                guard let address = contact.address(blockchainUid: token.blockchainType.uid) else {
                    return nil
                }

                return Contact(uid: contact.uid, name: contact.name, address: address.address)
            }
            .sorted { $0.name ?? "" < $1.name ?? "" }

        let recentAddress = recentlySentManager.recentlySent ? try? Core.shared.recentAddressStorage.address(blockchainUid: token.blockchainType.uid) : nil

        recentContact = recentAddress.map { address in
            Contact(uid: "recent", name: contacts.first(where: { $0.address.lowercased() == address.lowercased() })?.name, address: address)
        }

        self.contacts = contacts

        defer {
            if let address {
                self.address = address
            }
        }

        securityCheckViewModel.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] checkState in
                self?.syncFromCheckState(checkState)
            }
            .store(in: &cancellables)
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
            if case let .send(fromAddress) = destination, fromAddress == success.address.raw, !token.sendToSelfAllowed {
                state = .invalid(CautionNew(
                    title: "send.address.invalid_address".localized,
                    text: "send.address_error.own_address".localized(token.coin.code),
                    type: .error
                ))
                securityCheckViewModel.check(address: nil)
            } else {
                securityCheckViewModel.check(address: success.address)
            }
        }
    }

    // A parser's own reason for refusing a well-formed address (a swap route that pays only one address
    // type, a send to self) is shown under the title; the chain's generic validation failure carries none.
    private static func caution(failure: AddressInput.Failure) -> CautionNew? {
        guard case let AddressParserChain.ParserError.fetchError(error) = failure.error,
              let description = (error as? LocalizedError)?.errorDescription
        else {
            return nil
        }

        return CautionNew(title: "send.address.invalid_address".localized, text: description, type: .error)
    }

    private func syncFromCheckState(_ checkState: AddressSecurityCheckViewModel.State) {
        switch checkState {
        case .idle:
            ()
        case .checking:
            state = .checking
        case let .completed(address, detectedTypes):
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

        var sourceStatPage: StatPage {
            switch self {
            case .swap: return .send
            default: return .swap
            }
        }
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
