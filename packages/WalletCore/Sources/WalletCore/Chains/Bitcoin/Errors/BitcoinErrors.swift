import BitcoinCore
import Foundation
import Hodler

extension HodlerPluginError: ConvertibleError {
    public var convertedError: Error {
        AppError.notSupportedByHodler
    }
}

extension BitcoinCoreErrors.AddressConversionErrors: ConvertibleError {
    public var convertedError: Error {
        AppError.addressInvalid
    }
}

extension ReplacementTransactionBuildError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .feeTooLow: return "alert.fee_too_low".localized
        case .rbfNotEnabled: return "alert.rbf_not_Enabled".localized
        case .invalidTransaction, .noPreviousOutput, .unableToReplace: return "alert.unable_to_replace".localized
        case .alreadyReplaced: return "alert.already_replaced".localized
        }
    }
}
