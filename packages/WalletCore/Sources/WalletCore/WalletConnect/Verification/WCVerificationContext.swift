import ReownWalletKit
import WalletConnectUtils

public struct WCVerificationContext {
    public let payload: WCRequestPayload
    public let verifyContext: VerifyContext?
    public let accountId: String
    public let approvedAccounts: [WalletConnectUtils.Account]
}
