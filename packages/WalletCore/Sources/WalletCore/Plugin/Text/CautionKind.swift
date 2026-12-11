import Foundation

/// A caution a plugin shows on a send or swap form: the host supplies its title, text and type.
public enum CautionKind: Equatable, Sendable {
    /// "Insufficient balance": the balance does not cover the amount and the fee. The value is put as is into the text
    /// ("The current %@ balance is below …"): it is the formatted balance the chain reports as insufficient
    /// (`AppValue.formattedShort()`, such as "0.01 TON", or "" when it does not format). That is usually the fee token's
    /// balance, but some chains pass the sent token's balance (Solana for an SPL shortfall); Zcash passes the fee token's
    /// coin code ("ZEC").
    case insufficientFeeBalance(String)
    /// "Insufficient balance"
    case insufficientBalance
    /// "Insufficient balance" with the plugin's own text, which says what the balance does not cover.
    case insufficientBalanceDescribed(String)
    /// "Minimum amount": the value is the formatted minimum.
    case minimumAmount(String)
    /// An error with the generic "Error" title and the plugin's text.
    case error(String)
    /// A warning with the generic "Warning" title and the plugin's text.
    case warning(String)
    /// A caution the plugin localized itself.
    case custom(title: String?, text: String, type: CautionType)
}
