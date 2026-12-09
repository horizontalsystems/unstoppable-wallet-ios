import Foundation
import WalletCore
import ZODLSwiftWalletSDK

/// A ZEC transfer.
struct ZcashSendPayload: ChainSendPayload {
    let amount: Decimal
    let recipient: Recipient
    let memo: String?
}

/// A failed ZEC transfer sent again, starting from the fee setting the resend picks.
struct ZcashResendPayload: ChainSendPayload {
    let amount: Decimal
    let recipient: Recipient
    let memo: String?
    let initialTransactionSettings: InitialTransactionSettings
}

/// The transparent balance moved to the shielded pool (no recipient) or to `recipient`.
struct ZcashShieldPayload: ChainSendPayload {
    let amount: Decimal
    let recipient: Recipient?
    let memo: String?
}

/// The Sapling balance moved to the Orchard pool.
struct ZcashMigrationPayload: ChainSendPayload {}

/// The fee of a ZEC send, when the proposal gives one.
struct ZcashFeePayload: ChainFeePayload {
    let fee: Decimal?
}

/// The ZIP-317 marginal fee of a ZEC send.
struct ZcashTransactionSettingsPayload: ChainTransactionSettingsPayload {
    let zip317MarginalFee: Zatoshi
}

/// The ZIP-317 marginal fee a ZEC send flow starts with; nil for the default.
struct ZcashInitialTransactionSettingsPayload: ChainInitialTransactionSettingsPayload {
    let zip317MarginalFee: Zatoshi?
}

extension SendData {
    static func zcash(amount: Decimal, recipient: Recipient, memo: String?) -> SendData {
        .chain(ZcashSendPayload(amount: amount, recipient: recipient, memo: memo))
    }

    static func zcashResend(amount: Decimal, recipient: Recipient, memo: String?, initialTransactionSettings: InitialTransactionSettings) -> SendData {
        .chain(ZcashResendPayload(amount: amount, recipient: recipient, memo: memo, initialTransactionSettings: initialTransactionSettings))
    }

    static func zcashShield(amount: Decimal, recipient: Recipient?, memo: String?) -> SendData {
        .chain(ZcashShieldPayload(amount: amount, recipient: recipient, memo: memo))
    }

    static var zcashMigration: SendData {
        .chain(ZcashMigrationPayload())
    }

    var zcashPayload: ZcashSendPayload? {
        chainPayload()
    }

    var zcashResendPayload: ZcashResendPayload? {
        chainPayload()
    }

    var zcashShieldPayload: ZcashShieldPayload? {
        chainPayload()
    }

    var isZcashMigration: Bool {
        (chainPayload() as ZcashMigrationPayload?) != nil
    }

    private func chainPayload<T: ChainSendPayload>() -> T? {
        if case let .chain(payload) = self {
            return payload as? T
        }
        return nil
    }
}

extension FeeData {
    static func zcash(fee: Decimal?) -> FeeData {
        .chain(ZcashFeePayload(fee: fee))
    }

    var zcashPayload: ZcashFeePayload? {
        if case let .chain(payload) = self {
            return payload as? ZcashFeePayload
        }
        return nil
    }
}

extension TransactionSettings {
    static func zcash(zip317MarginalFee: Zatoshi) -> TransactionSettings {
        .chain(ZcashTransactionSettingsPayload(zip317MarginalFee: zip317MarginalFee))
    }

    var zcashZip317MarginalFee: Zatoshi? {
        if case let .chain(payload) = self {
            return (payload as? ZcashTransactionSettingsPayload)?.zip317MarginalFee
        }
        return nil
    }
}

extension InitialTransactionSettings {
    static func zcash(zip317MarginalFee: Zatoshi?) -> InitialTransactionSettings {
        .chain(ZcashInitialTransactionSettingsPayload(zip317MarginalFee: zip317MarginalFee))
    }

    var zcashPayload: ZcashInitialTransactionSettingsPayload? {
        if case let .chain(payload) = self {
            return payload as? ZcashInitialTransactionSettingsPayload
        }
        return nil
    }
}
