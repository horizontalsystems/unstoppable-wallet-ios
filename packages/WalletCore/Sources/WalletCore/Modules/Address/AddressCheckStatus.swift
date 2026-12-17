import SwiftUI

/// What the Enter Address input shows of the phishing check of its address
enum AddressCheckStatus: Equatable {
    case checking
    case clear
    case detected
    case notAvailable

    /// `isActive`: the check runs for the token and is switched on. Nothing is shown when it does not run, nor for an
    /// empty or invalid address; `N/A` only when the check itself failed
    static func resolve(isActive: Bool, state: AddressViewModel.State, outcome: AddressSecurityCheckViewModel.CheckState?) -> AddressCheckStatus? {
        guard isActive else {
            return nil
        }

        switch state {
        case .empty, .invalid:
            return nil
        case .checking:
            return .checking
        case let .valid(resolvedAddress):
            if resolvedAddress.isPhishing {
                return .detected
            }

            if outcome == .notAvailable {
                return .notAvailable
            }

            return .clear
        }
    }

    var inputStatus: ThemeInputStatus {
        ThemeInputStatus(icon: Image.defenseIcon, text: text, colorStyle: colorStyle, identifier: TestTags.enterAddressCheckStatus)
    }

    var inputState: ThemeInputState {
        switch self {
        case .clear: return .success
        case .detected: return .error
        case .checking, .notAvailable: return .normal
        }
    }

    private var text: String {
        switch self {
        case .checking: return "send.address.phishing_check.checking".localized
        case .clear: return "send.address.phishing_check.clear".localized
        case .detected: return "send.address.phishing_check.detected".localized
        case .notAvailable: return "send.address.phishing_check.not_available".localized
        }
    }

    private var colorStyle: ColorStyle {
        switch self {
        case .checking: return .andy
        case .clear: return .green
        case .detected: return .red
        case .notAvailable: return .secondary
        }
    }
}

/// Whether an address picked from a list (Recents, Contacts, Wallets) goes on at once, without waiting for its check
enum AddressRowSelection {
    /// `pending`: the picked address waiting for its parse. `parsedText`: the input text a valid parse result was run
    /// for; a result of another text (a slower parse of what the field held before) never finishes the pick.
    /// `isBlocked`: the page may not finish with the parsed address (it must change and this is the initial one)
    static func finishes(pending: String, parsedText: String, isBlocked: Bool) -> Bool {
        pending == parsedText && !isBlocked
    }
}
