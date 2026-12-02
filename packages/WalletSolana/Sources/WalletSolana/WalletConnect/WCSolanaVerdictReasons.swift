import WalletCore

extension WCVerdictReason {
    /// The ids are the names of the core cases these reasons replaced.
    static var solanaMessageIsTransaction: WCVerdictReason {
        .plugin(id: "solanaMessageIsTransaction", message: String(localized: "wallet_connect.verdict.solana_message_is_transaction", bundle: .module))
    }

    static var solanaMessageUnreadable: WCVerdictReason {
        .plugin(id: "solanaMessageUnreadable", message: String(localized: "wallet_connect.verdict.solana_message_unreadable", bundle: .module))
    }
}
