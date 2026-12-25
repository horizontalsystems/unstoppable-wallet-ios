import Foundation

/// The host's words for the plugin vocabulary, here and in the extensions below. Internal on purpose: a chain package
/// names a case and never reads the host's strings itself.
extension SendFieldTitle {
    var localized: String {
        switch self {
        case .networkFee: return "fee_settings.network_fee".localized
        case .fee: return "send.confirmation.fee".localized
        case .memo: return "send.confirmation.memo".localized
        case .to: return "send.confirmation.to".localized
        case .method: return "send.confirmation.method".localized
        case let .custom(text): return text
        }
    }

    /// The title a fee or value field shows: the fee titles carry the network fee explanation, as the fee rows do.
    var informedTitle: CustomStringConvertible {
        switch self {
        case .networkFee, .fee: return ComponentInformedTitle(localized, info: .fee)
        case .memo, .to, .method, .custom: return localized
        }
    }
}

extension SendFieldValue {
    var localized: String {
        switch self {
        case .swap: return "swap.title".localized
        case .completed: return "transactions.completed".localized
        case .unparsedTransaction: return "transactions.unknown_transaction.description".localized
        case let .custom(text): return text
        }
    }
}

extension SendFieldIcon {
    /// The name of the image in the asset catalog.
    var assetName: String {
        switch self {
        case .outgoing: return "arrow_m_up"
        case .lock: return "lock_filled"
        }
    }
}

extension CautionKind {
    var cautionNew: CautionNew {
        switch self {
        case let .insufficientFeeBalance(value):
            return CautionNew(
                title: "fee_settings.errors.insufficient_balance".localized,
                text: "fee_settings.errors.insufficient_balance.info".localized(value),
                type: .error
            )
        case .insufficientBalance:
            return CautionNew(title: "fee_settings.errors.insufficient_balance".localized, text: "swap.insufficient_balance".localized, type: .error)
        case let .insufficientBalanceDescribed(text):
            return CautionNew(title: "fee_settings.errors.insufficient_balance".localized, text: text, type: .error)
        case let .minimumAmount(value):
            return CautionNew(
                title: "send.amount_error.minimum_amount.title".localized,
                text: "send.amount_error.minimum_amount.description".localized(value),
                type: .error
            )
        case let .error(text):
            return CautionNew(title: "ethereum_transaction.error.title".localized, text: text, type: .error)
        case let .warning(text):
            return CautionNew(title: "alert.warning".localized, text: text, type: .warning)
        case let .custom(title, text, type):
            return CautionNew(title: title, text: text, type: type)
        }
    }
}

extension AddressValidationIssue {
    var cautionNew: CautionNew {
        switch self {
        case .invalidAddress:
            return CautionNew(title: nil, text: "send.address.invalid_address".localized, type: .error)
        case let .ownAddress(coinCode):
            return CautionNew(title: "send.address.invalid_address".localized, text: "send.address_error.own_address".localized(coinCode), type: .error)
        case let .custom(title, text):
            return CautionNew(title: title, text: text, type: .error)
        }
    }
}

extension PluginErrorDescription {
    var localized: String {
        switch self {
        case .invalidAddress: return "send.address.invalid_address".localized
        case .insufficientBalance: return "fee_settings.errors.insufficient_balance".localized
        case .sendInProgress: return "error.send.in_progress".localized
        case .sendToSelf: return "error.send.self_transfer".localized
        case .invalidContractAddress: return "add_token.invalid_contract_address".localized
        case let .contractAddressNotFound(blockchain): return "add_token.contract_address_not_found".localized(blockchain)
        case .tokenSyncing: return "send.token_syncing".localized
        case .tokenNotSynced: return "send.token_not_synced".localized
        case let .custom(text): return text
        }
    }
}

extension ActionTitle {
    var localized: String {
        switch self {
        case .send: return "button.send".localized
        case .resend: return "button.resend".localized
        case let .custom(text): return text
        }
    }

    /// The asset catalog icon of an option row with this title; nil shows none.
    var icon: String? {
        switch self {
        case .resend: return TransactionInfoModule.resendIcon
        case .send, .custom: return nil
        }
    }
}
