import ReownWalletKit
import WalletConnectUtils

public struct WCVerificationContext {
    public let payload: WCRequestPayload
    let verifyContext: VerifyContext?
    let accountId: String
    let approvedAccounts: [WalletConnectUtils.Account]
}
