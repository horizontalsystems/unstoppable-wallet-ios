import Foundation

extension TransferEvent {
    /// A token the user doesn't hold as a wallet (like a phishing token) or a zero value. Sent "from"
    /// the user by someone else, it is a transfer the user never made, to a look-alike of an address
    /// they use
    var isPoisoning: Bool {
        switch value.kind {
        case .raw, .unknownToken: return true
        default: return value.zeroValue
        }
    }
}
