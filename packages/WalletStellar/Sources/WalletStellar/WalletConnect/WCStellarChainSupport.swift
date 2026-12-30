import MarketKit
import WalletConnectUtils
import WalletCore

class WCStellarChainSupport: IWCChainSupport {
    private static let pubnet = WalletConnectUtils.Blockchain(namespace: WCNamespace.stellar, reference: "pubnet")

    let namespace = WCNamespace.stellar
    let supportedMethods = ["stellar_signXDR", "stellar_signAndSubmitXDR"]
    let supportedEvents = ["connect", "disconnect", "message"]

    private let accountId: (WalletCore.Account) -> String?

    /// `accountId`: the Stellar account id of an account, `nil` when it is not known.
    init(accountId: @escaping (WalletCore.Account) -> String?) {
        self.accountId = accountId
    }

    func supportedChains(account: WalletCore.Account) -> [WalletConnectUtils.Blockchain] {
        guard Self.canSign(account: account) else {
            return []
        }
        return [Self.pubnet].compactMap { $0 }
    }

    func account(chain: WalletConnectUtils.Blockchain, account: WalletCore.Account) -> WalletConnectUtils.Account? {
        guard Self.canSign(account: account),
              chain == Self.pubnet,
              let accountId = accountId(account)
        else {
            return nil
        }

        return try? WalletConnectUtils.Account(blockchain: chain, accountAddress: accountId)
    }

    func blockchainType(chain: WalletConnectUtils.Blockchain) -> BlockchainType? {
        chain == Self.pubnet ? .stellar : nil
    }

    private static func canSign(account: WalletCore.Account) -> Bool {
        StellarKeyRefs.key(accountType: account.type) != nil
    }
}
