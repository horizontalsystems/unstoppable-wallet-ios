import Foundation
import MarketKit

/// Drops the `/v3/rate` routes this app cannot execute, judged from the venue's `executionType` (a rate
/// route carries no `execution` yet): a vault deposit (`thorchain_deposit`) sold from a chain whose
/// deposit cannot carry the route memo, and `stellar_broker` routes (an interactive WebSocket session
/// this app does not run). A route naming no provider is dropped too: it has no venue to preview
/// against. An unknown execution type is kept; the preview decides.
enum USwapRouteFilter {
    static let vaultExecutionType = "thorchain_deposit"
    static let stellarBrokerExecutionType = "stellar_broker"

    static func filter(
        _ routes: [USwapMultiSwapApi.RateQuote],
        tokenIn: Token,
        vaultDepositChains: Set<BlockchainType> = [],
        executionType: (String) -> String?
    ) -> [USwapMultiSwapApi.RateQuote] {
        routes.filter { route in
            !route.providerId.isEmpty && isExecutable(
                executionType: executionType(route.providerId),
                tokenIn: tokenIn,
                vaultDepositChains: vaultDepositChains
            )
        }
    }

    static func isExecutable(executionType: String?, tokenIn: Token, vaultDepositChains: Set<BlockchainType> = []) -> Bool {
        switch executionType {
        case stellarBrokerExecutionType:
            return false
        case vaultExecutionType:
            return supportsVaultDeposit(blockchainType: tokenIn.blockchainType, vaultDepositChains: vaultDepositChains)
        default:
            return true
        }
    }

    /// Whether an instruction (of a preview or a commit) is the one its venue promises, checked for a vault
    /// venue sold from Tron only: there anything but a vault deposit is refused, since a transfer to the vault
    /// without the memo strands the funds. A preview without an instruction is refused too: commit accepts
    /// only a transfer after it.
    static func isExpected(execution: USwapMultiSwapApi.Execution?, executionType: String?, blockchainType: BlockchainType) -> Bool {
        guard executionType == vaultExecutionType, blockchainType == .tron else {
            return true
        }
        if case .thorchainDeposit = execution {
            return true
        }
        return false
    }

    /// A vault deposit needs the swap memo to reach the vault. The app can carry it on chains whose
    /// memo is public on-chain (UTXO OP_RETURN, THORChain / Maya memo), inside a server-built EVM
    /// transaction (calldata / router call), or through a vault's shielded memo address on Zcash.
    /// `vaultDepositChains` adds the chains only some builders cover (`USwapFinalQuoteFactory`): Tron, whose
    /// built-in builder signs the server's transaction, memo included. Solana and XRP deposits built here
    /// carry no text memo, so they are not offered as a sell side even when the server quotes them.
    static func supportsVaultDeposit(blockchainType: BlockchainType, vaultDepositChains: Set<BlockchainType> = []) -> Bool {
        blockchainType.isEvm || blockchainType == .zcash || blockchainType.memoType == .onChainPublic
            || vaultDepositChains.contains(blockchainType)
    }
}
