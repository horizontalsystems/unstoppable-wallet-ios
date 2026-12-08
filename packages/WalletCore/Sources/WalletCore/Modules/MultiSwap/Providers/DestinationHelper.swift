import BitcoinCore
import EvmKit
import Foundation
import MarketKit

public enum DestinationHelper {
    /// The account's unified address built from the receivers a route's `addressRules` name: the running
    /// wallet's only, no fallback.
    static func unifiedAddress(token: Token, receivers: [ZcashReceiver]) async throws -> String {
        guard let account = Core.shared.accountManager.activeAccount else {
            throw SwapError.noActiveAccount
        }

        guard let capability = Core.shared.registry.swapCapability(for: token.blockchainType),
              let built = try await capability.swapAddress(token: token, account: account, receivers: receivers.map(\.rawValue), allowGenerated: false)
        else {
            throw SwapError.noDestinationAddress
        }

        return built.address
    }

    /// The ZEC destination for a unified-rule route: the account's unified address built from `receivers`
    /// when the wallet runs, else `temporary` (if it is the active account's), else the address the plugin
    /// derives from the account (`nonExisting`, cached by the caller).
    static func resolveDestinationUnified(token: Token, receivers: [ZcashReceiver], temporary: Destination? = nil) async throws -> Destination {
        let capability = Core.shared.registry.swapCapability(for: token.blockchainType)

        // a running wallet names its own address; without an active account `unifiedAddress` throws
        if capability != nil, Core.shared.adapterManager.adapter(for: token) != nil {
            let address = try await unifiedAddress(token: token, receivers: receivers)
            return .init(address: address, type: .existing)
        }

        let account = Core.shared.accountManager.activeAccount

        if let temporary = usableTemporary(temporary, activeAccountId: account?.id) {
            return temporary
        }

        guard let capability else {
            throw SwapError.noDestinationAddress
        }

        guard let account else {
            throw SwapError.noActiveAccount
        }

        guard let built = try await capability.swapAddress(token: token, account: account, receivers: receivers.map(\.rawValue), allowGenerated: true) else {
            throw SwapError.noDestinationAddress
        }

        return .init(address: built.address, type: built.existing ? .existing : .nonExisting, accountId: built.existing ? nil : account.id)
    }

    /// `temporary` when it was generated for the active account: a destination cached for another account (an
    /// account switch inside a quote's window) is never named.
    static func usableTemporary(_ temporary: Destination?, activeAccountId: String?) -> Destination? {
        guard let temporary, let activeAccountId, temporary.accountId == activeAccountId else {
            return nil
        }

        return temporary
    }

    public static func resolveDestination(token: Token, temporary: Destination? = nil) async throws -> Destination {
        let blockchainType = token.blockchainType
        let capability = Core.shared.registry.swapCapability(for: blockchainType)
        let adapter = Core.shared.adapterManager.adapter(for: token)

        switch adapter.flatMap({ capability?.swapExistingDestinationAddress(token: token, adapter: $0) }) {
        case let .address(address)?:
            return .init(address: address, type: .existing)
        case .unavailable?: ()
        case nil:
            if let adapter = adapter as? IDepositAdapter {
                return .init(address: adapter.receiveAddress.address, type: .existing)
            }
        }

        guard let account = Core.shared.accountManager.activeAccount else {
            throw SwapError.noActiveAccount
        }

        // an EVM address is derived from the account even when a temporary one is given
        if !blockchainType.isEvm, let temporary = usableTemporary(temporary, activeAccountId: account.id) {
            return temporary
        }

        return try await resolveDestination(token: token, account: account)
    }

    /// The token's address in `account`, derived from the account alone: no running adapter is consulted and the
    /// account need not be the active one. For Zcash, `zcash` picks the kind of address; swaps use the default
    /// transparent one
    static func resolveDestination(token: Token, account: Account, zcash: ZcashKind = .transparent) async throws -> Destination {
        let blockchainType = token.blockchainType

        if blockchainType.isEvm {
            let address = try AccountAddress.evmAddress(account: account, blockchainType: blockchainType)

            return .init(address: address.eip55, type: .existing)
        }

        // until the plugin answers by kind
        if blockchainType == .zcash {
            let address: String
            switch zcash {
            case .transparent:
                address = try await ZcashAdapter.firstAddress(accountType: account.type, addressType: .transparent)
            case .shielded:
                address = try await ZcashAdapter.firstAddress(accountType: account.type, addressType: .shielded)
            case .unified:
                address = try await ZcashAdapter.firstUnifiedAddress(accountType: account.type)
            }

            return .init(address: address, type: .nonExisting, accountId: account.id)
        }

        if let capability = Core.shared.registry.swapCapability(for: blockchainType),
           let address = try await capability.swapDestinationAddress(token: token, account: account)
        {
            return .init(address: address, type: .nonExisting, accountId: account.id)
        }

        let address: String
        switch blockchainType {
        case .bitcoin:
            address = try BitcoinAdapter.firstAddress(accountType: account.type, tokenType: token.type)
        case .bitcoinCash:
            address = try BitcoinCashAdapter.firstAddress(accountType: account.type, tokenType: token.type)
        case .ecash:
            address = try ECashAdapter.firstAddress(accountType: account.type)
        case .dash:
            address = try DashAdapter.firstAddress(accountType: account.type)
        case .litecoin:
            address = try LitecoinAdapter.firstAddress(accountType: account.type, tokenType: token.type)
        case .tron:
            address = try AccountAddress.tronAddress(account: account).base58
        default:
            throw SwapError.noDestinationAddress
        }

        return .init(address: address, type: .nonExisting, accountId: account.id)
    }

    /// The addresses that fund a deposit: on a UTXO chain EVERY address holding a spendable
    /// output (a superset of whichever selection the deposit will make at the user's fee rate, so the AML
    /// precheck covers the real inputs), otherwise the single receive address. Empty when the sender
    /// cannot be determined.
    public static func sourceAddresses(token: Token) async -> [String] {
        let adapterManager = Core.shared.adapterManager

        if let adapter = adapterManager.adapter(for: token) as? ISendBitcoinAdapter {
            let outputs = adapter.unspentOutputs(filters: UtxoFilters())

            // An output whose address is unknown (missing or blank) could fund the deposit unchecked: the set is then
            // undeterminable, which the precheck treats as inconclusive (fails closed).
            guard outputs.allSatisfy({ !($0.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty }) else {
                return []
            }

            return Array(Set(outputs.compactMap(\.address))).sorted()
        }

        // Non-UTXO chains: return the single deposit/receive address
        if let adapter = adapterManager.adapter(for: token) as? IDepositAdapter {
            return [adapter.receiveAddress.address]
        }

        return []
    }
}

extension DestinationHelper {
    public struct Destination {
        public let address: String
        let type: ResolvedType
        /// The account a generated (`nonExisting`) address was derived for; nil for an existing one.
        let accountId: String?

        init(address: String, type: ResolvedType, accountId: String? = nil) {
            self.address = address
            self.type = type
            self.accountId = accountId
        }
    }

    enum ResolvedType {
        case existing
        case nonExisting
    }

    enum SwapError: Error {
        case noActiveAccount
        case noDestinationAddress
    }

    /// The kind of Zcash address `resolveDestination(token:account:zcash:)` derives
    enum ZcashKind {
        /// The default transparent address
        case transparent
        /// The address the wallet's receive screen shows: unified, or Sapling for a viewing key with a Sapling part.
        /// For sending only: a swap route refuses a Sapling recipient
        case shielded
        /// Always a unified address, never a Sapling one: for swap recipients
        case unified
    }
}
