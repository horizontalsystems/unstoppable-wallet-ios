import MarketKit
import MoneroKit
import WalletCore

/// A Monero transfer, with the outputs the user picked (nil: the wallet picks them).
struct MoneroSendPayload: ChainSendPayload {
    let token: Token
    let amount: MoneroSendAmount
    let address: String
    let memo: String?
    let selectedKeyImages: [String]?
}

/// What the priority screen needs to estimate the fee of a Monero send.
struct MoneroFeePayload: ChainFeePayload {
    let amount: MoneroSendAmount
    let address: String
}

/// The priority the user chose for a Monero send.
struct MoneroTransactionSettingsPayload: ChainTransactionSettingsPayload {
    let priority: MoneroKit.SendPriority
}

extension SendData {
    static func monero(token: Token, amount: MoneroSendAmount, address: String, memo: String?, selectedKeyImages: [String]?) -> SendData {
        .chain(MoneroSendPayload(token: token, amount: amount, address: address, memo: memo, selectedKeyImages: selectedKeyImages))
    }

    var moneroPayload: MoneroSendPayload? {
        if case let .chain(payload) = self {
            return payload as? MoneroSendPayload
        }
        return nil
    }
}

extension FeeData {
    static func monero(amount: MoneroSendAmount, address: String) -> FeeData {
        .chain(MoneroFeePayload(amount: amount, address: address))
    }

    var moneroPayload: MoneroFeePayload? {
        if case let .chain(payload) = self {
            return payload as? MoneroFeePayload
        }
        return nil
    }
}

extension TransactionSettings {
    static func monero(priority: MoneroKit.SendPriority) -> TransactionSettings {
        .chain(MoneroTransactionSettingsPayload(priority: priority))
    }

    var moneroPriority: MoneroKit.SendPriority? {
        if case let .chain(payload) = self {
            return (payload as? MoneroTransactionSettingsPayload)?.priority
        }
        return nil
    }
}
