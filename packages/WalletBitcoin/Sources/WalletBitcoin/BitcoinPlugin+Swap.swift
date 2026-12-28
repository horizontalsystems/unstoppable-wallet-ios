import BitcoinCore
import Foundation
import MarketKit
import WalletCore

extension BitcoinPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapUtxoFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    /// The address depends on the token's derivation or address type: see `swapDestinationAddress(token:account:)`.
    public func swapDestinationAddress(blockchainType _: BlockchainType, account _: Account) throws -> String? {
        nil
    }

    public func swapDestinationAddress(token: Token, account: Account) async throws -> String? {
        switch token.blockchainType {
        case .bitcoin: return try BitcoinAdapter.firstAddress(accountType: account.type, tokenType: token.type)
        case .bitcoinCash: return try BitcoinCashAdapter.firstAddress(accountType: account.type, tokenType: token.type)
        case .ecash: return try ECashAdapter.firstAddress(accountType: account.type)
        case .litecoin: return try LitecoinAdapter.firstAddress(accountType: account.type, tokenType: token.type)
        case .dash: return try DashAdapter.firstAddress(accountType: account.type)
        default: return nil
        }
    }

    /// The address of every unspent output, a superset of the ones the deposit will spend.
    public func swapSourceAddresses(token _: Token, adapter: IAdapter) -> [String]? {
        guard let adapter = adapter as? ISendBitcoinAdapter else {
            return nil
        }

        let outputs = adapter.unspentOutputs(filters: UtxoFilters())

        // An output whose address is unknown (missing or blank) could fund the deposit unchecked: the set is then
        // undeterminable, which the precheck treats as inconclusive (fails closed).
        guard outputs.allSatisfy({ !($0.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty }) else {
            return []
        }

        return Array(Set(outputs.compactMap(\.address))).sorted()
    }
}

extension BitcoinPlugin: PaymentCapability {}
