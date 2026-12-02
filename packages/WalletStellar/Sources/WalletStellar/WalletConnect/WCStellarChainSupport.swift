import MarketKit
import WalletConnectUtils
import WalletCore

class WCStellarChainSupport: IWCChainSupport {
    private static let pubnet = WalletConnectUtils.Blockchain(namespace: WCNamespace.stellar, reference: "pubnet")

    let namespace = WCNamespace.stellar
    let supportedMethods = ["stellar_signXDR", "stellar_signAndSubmitXDR"]
    let supportedEvents = ["connect", "disconnect", "message"]

    func supportedChains(account: WalletCore.Account) -> [WalletConnectUtils.Blockchain] {
        guard Self.canSign(account: account) else {
            return []
        }
        return [Self.pubnet].compactMap { $0 }
    }

    func account(chain: WalletConnectUtils.Blockchain, account: WalletCore.Account) -> WalletConnectUtils.Account? {
        guard Self.canSign(account: account),
              chain == Self.pubnet,
              let accountId = try? StellarKitManager.accountId(accountType: account.type)
        else {
            return nil
        }

        return try? WalletConnectUtils.Account(blockchain: chain, accountAddress: accountId)
    }

    func blockchainType(chain: WalletConnectUtils.Blockchain) -> BlockchainType? {
        chain == Self.pubnet ? .stellar : nil
    }

    private static func canSign(account: WalletCore.Account) -> Bool {
        switch account.type {
        case .mnemonic, .stellarSecretKey: return true
        default: return false
        }
    }
}
