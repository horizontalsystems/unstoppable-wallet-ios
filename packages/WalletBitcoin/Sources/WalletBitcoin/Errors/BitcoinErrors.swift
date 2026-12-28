import BitcoinCore
import Foundation
import Hodler
import WalletCore

extension HodlerPluginError: @retroactive ConvertibleError {
    public var convertedError: Error {
        AppError.notSupportedByHodler
    }
}

extension BitcoinCoreErrors.AddressConversionErrors: @retroactive ConvertibleError {
    public var convertedError: Error {
        AppError.addressInvalid
    }
}

extension ReplacementTransactionBuildError: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .feeTooLow: return String(localized: "alert.fee_too_low", bundle: .module)
        case .rbfNotEnabled: return String(localized: "alert.rbf_not_Enabled", bundle: .module)
        case .invalidTransaction, .noPreviousOutput, .unableToReplace: return String(localized: "alert.unable_to_replace", bundle: .module)
        case .alreadyReplaced: return String(localized: "alert.already_replaced", bundle: .module)
        }
    }
}
