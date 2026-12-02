import MarketKit
import WalletConnectUtils

public protocol IWCChainSupport: AnyObject {
    var namespace: String { get }
    var supportedMethods: [String] { get }
    var supportedEvents: [String] { get }
    func supportedChains(account: Account) -> [WalletConnectUtils.Blockchain]
    func account(chain: WalletConnectUtils.Blockchain, account: Account) -> WalletConnectUtils.Account?
    func blockchainType(chain: WalletConnectUtils.Blockchain) -> BlockchainType?
}
