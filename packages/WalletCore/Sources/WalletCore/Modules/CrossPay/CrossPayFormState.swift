import Foundation

/// A CrossPay quote: what the sender pays in the pay token for the entered exact output.
enum CrossPayQuoteState: Equatable {
    case loading
    case success(payAmount: Decimal)
    case error(CrossPayError)

    static func == (lhs: CrossPayQuoteState, rhs: CrossPayQuoteState) -> Bool {
        switch (lhs, rhs) {
        case (.loading, .loading): return true
        case let (.success(lhsAmount), .success(rhsAmount)): return lhsAmount == rhsAmount
        case let (.error(lhsError), .error(rhsError)): return lhsError.errorDescription == rhsError.errorDescription
        default: return false
        }
    }
}

/// What the `You will pay` cell and the button of the CrossPay tab show for the tab's inputs.
struct CrossPayFormState: Equatable {
    enum PayText: Equatable {
        case selectToken
        case quoting
        case amount(Decimal, insufficient: Bool)
        case error(String)
    }

    enum Step: Equatable {
        case required(String)
        case pending(String)
    }

    enum PayWalletState: Equatable {
        case ready
        case syncing
        case notSynced
    }

    enum Button: Equatable {
        case noInternet
        case selectReceiveToken
        case enterAmount
        case enterAddress
        case selectPayToken
        case tokenSyncing
        case tokenNotSynced
        case quoting
        case insufficientBalance
        case error(String)
        case stepRequired(String)
        case stepPending(String)
        case next(enabled: Bool)
    }

    let payText: PayText
    let button: Button

    static func resolve(
        isReachable: Bool,
        hasReceiveToken: Bool,
        hasAmount: Bool,
        hasAddress: Bool,
        hasPayToken: Bool,
        payWalletState: PayWalletState,
        quote: CrossPayQuoteState?,
        payBalance: Decimal?,
        step: Step?,
        hasSendData: Bool
    ) -> CrossPayFormState {
        CrossPayFormState(
            payText: payText(hasPayToken: hasPayToken, quote: quote, payBalance: payBalance),
            button: button(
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
        )
    }
}

private extension CrossPayFormState {
    static func payText(hasPayToken: Bool, quote: CrossPayQuoteState?, payBalance: Decimal?) -> PayText {
        if case let .error(error) = quote {
            return .error(error.title)
        }

        guard hasPayToken else {
            return .selectToken
        }

        switch quote {
        case .loading: return .quoting
        case let .success(payAmount): return .amount(payAmount, insufficient: isInsufficient(payAmount: payAmount, payBalance: payBalance))
        case .error, .none: return .amount(0, insufficient: false)
        }
    }

    /// The order follows the frames: the amount, then the address, then the pay token
    static func button(
        isReachable: Bool,
        hasReceiveToken: Bool,
        hasAmount: Bool,
        hasAddress: Bool,
        hasPayToken: Bool,
        payWalletState: PayWalletState,
        quote: CrossPayQuoteState?,
        payBalance: Decimal?,
        step: Step?,
        hasSendData: Bool
    ) -> Button {
        guard isReachable else {
            return .noInternet
        }

        guard hasReceiveToken else {
            return .selectReceiveToken
        }

        guard hasAmount else {
            return .enterAmount
        }

        guard hasAddress else {
            return .enterAddress
        }

        if case let .error(error) = quote {
            return .error(error.title)
        }

        guard hasPayToken else {
            return .selectPayToken
        }

        switch payWalletState {
        case .syncing: return .tokenSyncing
        case .notSynced: return .tokenNotSynced
        case .ready: ()
        }

        switch quote {
        case .loading:
            return .quoting
        case let .success(payAmount):
            switch step {
            case let .required(title): return .stepRequired(title)
            case let .pending(title): return .stepPending(title)
            case .none: ()
            }

            // a pay token the user does not hold has a zero balance, so it reads the same
            if isInsufficient(payAmount: payAmount, payBalance: payBalance) {
                return .insufficientBalance
            }
        case .error, .none:
            ()
        }

        return .next(enabled: hasSendData)
    }

    static func isInsufficient(payAmount: Decimal, payBalance: Decimal?) -> Bool {
        payBalance.map { payAmount > $0 } ?? false
    }
}
