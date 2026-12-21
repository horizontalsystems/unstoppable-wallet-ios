import Foundation
import MarketKit
import WalletCore

extension MoneroPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapMoneroFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .monero else {
            return nil
        }

        return MoneroAdapter.address(accountType: account.type)
    }

    /// The running wallet's receive address. Until the wallet has opened it is empty, and the account's derived
    /// address does not stand in for it: that is account 0's, while the wallet may use another account.
    public func swapExistingDestinationAddress(token _: Token, adapter: IAdapter) -> SwapExistingDestination? {
        guard let adapter = adapter as? MoneroAdapter else {
            return nil
        }

        let address = adapter.receiveAddress.address
        return address.isEmpty ? .notReady : .address(address)
    }

    /// An enabled wallet without an adapter has no address yet either: still being created (the fastest node being
    /// resolved, a retry pending), or, once every retry failed, not available until a refresh. Never the derived one.
    public func swapDestinationWithoutAdapter(token: Token) -> SwapExistingDestination? {
        guard token.blockchainType == .monero else {
            return nil
        }

        // Only for the active account: after a switch its own creation is still pending.
        guard let accountId = accountManager.activeAccount?.id else {
            return .notReady
        }

        return hasGivenUpAdapterCreation(accountId: accountId) ? .walletUnavailable : .notReady
    }
}

extension MoneroPlugin: PaymentCapability {}
