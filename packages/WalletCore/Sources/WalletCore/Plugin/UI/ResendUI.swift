import Foundation

/// Supplies the screen that replaces a pending transaction of a plugin's blockchains: speed up or cancel.
public protocol ResendUI: ChainUI {
    /// Presents the resend screen for `record` and returns true; false when the record is not the plugin's, so the
    /// built-in screens are tried. `adapter` is the transactions adapter of the record's source. Throws when the
    /// transaction cannot be replaced: the info screen shows the error's description.
    ///
    /// Asked for the rows `TransactionSummary.showsResendOptions` offers, before the built-in screens. Called on the
    /// main thread.
    @MainActor
    func presentResend(record: TransactionRecord, adapter: ITransactionsAdapter, type: ResendTransactionType) throws -> Bool
}
