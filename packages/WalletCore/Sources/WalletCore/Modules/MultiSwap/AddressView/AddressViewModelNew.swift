import Combine
import MarketKit
import RxSwift
import SwiftUI
import UIKit

public class AddressViewModelNew: ObservableObject {
    private var addressParserDisposeBag = DisposeBag()

    private var addressUriParser: AddressUriParser
    private let parserChain: AddressParserChain

    let blockchainType: BlockchainType?
    private let contactBookManager: ContactBookManager = Core.shared.contactManager
    private let showContacts: Bool

    private var expectedTextValue: String? = nil

    @Published public var text: String = "" {
        didSet {
            if text == oldValue { return }
            sync()
        }
    }

    @Published public var result: AddressInput.Result = .idle {
        didSet {
            if result == oldValue { return }
            syncCheckingState()
        }
    }

    @Published var checkingState: RightChecking.State = .idle

    public convenience init(initial: AddressInput.Initial) {
        self.init(initial: initial, parserFilter: nil)
    }

    init(initial: AddressInput.Initial, parserFilter: AddressParserFactory.ParserFilter?, isSwapRecipient: Bool = false) {
        addressUriParser = AddressParserFactory.parser(blockchainType: initial.blockchainType, tokenType: nil)
        parserChain = AddressParserFactory.parserChain(blockchainType: initial.blockchainType, filter: parserFilter, isSwapRecipient: isSwapRecipient)

        blockchainType = initial.blockchainType

        // show contact book if initial shows and we have contacts for defined blockchain
        if let blockchainType, initial.showContacts {
            showContacts = !contactBookManager.contacts(blockchainUid: blockchainType.uid).isEmpty
        } else {
            showContacts = false
        }

        sync()
    }

    private func sync() {
        if text == expectedTextValue { // avoid double sync already updated text from 'uri'
            return
        }
        expectedTextValue = nil

        addressParserDisposeBag = DisposeBag()

        guard !text.isEmpty else {
            result = .idle
            return
        }

        result = .loading(text)

        let text = text
        // check uri
        do {
            let uri = try checkUri(text: text)

            if let uri { // we must show address from uri
                expectedTextValue = uri.address
                self.text = uri.address
            }

            // get address from uri or all text
            let address = uri?.address ?? text
            // try to parse by chain this address/text
            parserChain
                .handle(address: address)
                .subscribeOn(ConcurrentDispatchQueueScheduler(qos: .userInitiated))
                .observeOn(MainScheduler.instance)
                .subscribe(
                    onSuccess: { [weak self] in self?.sync($0, uri: uri) },
                    onError: { [weak self] in self?.sync($0, text: text) }
                )
                .disposed(by: addressParserDisposeBag)
        } catch {
            result = .invalid(.init(text: text, error: error))
        }
    }

    private func syncCheckingState() {
        switch result {
        case .loading: checkingState = .loading
        case .valid: checkingState = .checked
        default: checkingState = .idle
        }
    }

    private func sync(_ address: Address?, uri: AddressUri?) {
        guard let address else {
            result = .idle
            return
        }

        result = .valid(.init(address: address, uri: uri))
    }

    private func sync(_ error: Error, text: String) {
        result = .invalid(.init(text: text, error: error))
    }

    private func checkUri(text: String) throws -> AddressUri? {
        do {
            return try addressUriParser.parse(url: text.trimmingCharacters(in: .whitespaces))
        } catch {
            switch error {
            case AddressUriParser.ParseError.noUri, AddressUriParser.ParseError.wrongUri:
                // there is no Uri or we can't handle. Just return nil
                return nil
            default:
                // there is right Uri, but wrong blockchain or token. Return Error
                throw error
            }
        }
    }
}

extension AddressViewModelNew {
    // Shortcut section
    var shortcuts: [ShortCutButtonType] {
        let items: [ShortCutButtonType] = showContacts ? [.icon("user")] : []
        return items + [.icon("scan"), .text("button.paste".localized)]
    }

    func onTap(index: Int) {
        let updatedIndex = index - (showContacts ? 1 : 0)
        switch updatedIndex {
        case -1:
            if let blockchainType {
                Coordinator.shared.present { _ in
                    ContactBookView(mode: .select(blockchainType, self), presented: true)
                        .ignoresSafeArea()
                }
            }
        case 0:
            Coordinator.shared.present { isPresented in
                ScanQrViewNew(isPresented: isPresented) { [weak self] in
                    self?.didFetch(qrText: $0)
                }
                .ignoresSafeArea()
            }
        case 1:
            if let text = UIPasteboard.general.string?.replacingOccurrences(of: "\n", with: " ") {
                self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        default: ()
        }
    }

    func onTapDelete() {
        text = ""
    }

    func didFetch(qrText: String) {
        text = qrText
    }
}

extension AddressViewModelNew: ContactBookSelectorDelegate {
    func onFetch(address: String) {
        text = address
    }
}

public enum AddressInput {
    public struct Initial {
        public let blockchainType: BlockchainType?
        public let showContacts: Bool

        public init(blockchainType: BlockchainType? = nil, showContacts: Bool = false) {
            self.blockchainType = blockchainType
            self.showContacts = showContacts
        }
    }

    public struct Success: Equatable {
        public let address: Address
        public let uri: AddressUri?
    }

    public struct Failure: Equatable {
        public let text: String
        public let error: Error

        public static func == (lhs: Failure, rhs: Failure) -> Bool {
            lhs.text == rhs.text &&
                lhs.error.localizedDescription == rhs.error.localizedDescription
        }
    }

    public enum Result: Equatable {
        case idle
        case loading(String)
        case valid(Success)
        case invalid(Failure)

        var text: String {
            switch self {
            case .idle: return ""
            case let .loading(text): return text
            case let .valid(success): return success.address.title
            case let .invalid(failure): return failure.text
            }
        }

        var isInvalid: Bool {
            switch self {
            case .invalid: return true
            default: return false
            }
        }
    }
}
