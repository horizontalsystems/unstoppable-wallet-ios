import WalletCore

extension WCVerdictReason {
    /// The ids are the names of the core cases these reasons replaced.
    static var solanaMessageIsTransaction: WCVerdictReason {
        .plugin(id: "solanaMessageIsTransaction", message: "wallet_connect.verdict.solana_message_is_transaction".localized)
    }

    static var solanaMessageUnreadable: WCVerdictReason {
        .plugin(id: "solanaMessageUnreadable", message: "wallet_connect.verdict.solana_message_unreadable".localized)
    }
}
