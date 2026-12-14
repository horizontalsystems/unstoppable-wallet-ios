import MarketKit
import WalletCore

extension StellarPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapStellarFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        guard blockchainType == .stellar else {
            return nil
        }

        return try StellarKitManager.accountId(accountType: account.type)
    }

    public func swapActivation(tokenOut: Token) -> SwapActivation? {
        StellarActivationHelper(kitManager: kitManager).activation(tokenOut: tokenOut)
    }
}

public extension StellarPlugin {
    /// Waits until the kit's account shows the trustline `step` activates, for 5 seconds at most; returns early when
    /// its task is cancelled.
    /// Horizon's submit is synchronous (returns after ledger inclusion), so the trustline exists on-chain once the
    /// activation is sent, but StellarKit's cached account doesn't refresh on send: this sync-polls the kit.
    func awaitTrustline(step: StellarActivationStep) async {
        let kit = kitManager.stellarKit
        for _ in 0 ..< 10 {
            kit?.sync()
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled {
                return
            }
            if kit?.account?.assetBalanceMap[step.asset] != nil {
                break
            }
        }
    }
}
