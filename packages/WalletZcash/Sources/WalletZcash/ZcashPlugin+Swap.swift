import Foundation
import MarketKit
import WalletCore

extension ZcashPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapZcashFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    /// The transparent address is derived asynchronously: see `swapDestinationAddress(token:account:)`.
    public func swapDestinationAddress(blockchainType _: BlockchainType, account _: Account) throws -> String? {
        nil
    }

    /// The account's transparent address, the one a swap delivers ZEC to when no wallet runs.
    public func swapDestinationAddress(token: Token, account: Account) async throws -> String? {
        try await swapDestinationAddress(token: token, account: account, kind: .transparent)
    }

    /// The account's address of `kind`, derived without a running adapter (see `ZcashAdapter.firstAddress` and
    /// `ZcashAdapter.firstUnifiedAddress`).
    public func swapDestinationAddress(token: Token, account: Account, kind: SwapAccountAddressKind) async throws -> String? {
        guard token.blockchainType == .zcash else {
            return nil
        }

        switch kind {
        case .transparent:
            return try await ZcashAdapter.firstAddress(accountType: account.type, addressType: .transparent)
        case .shielded:
            return try await ZcashAdapter.firstAddress(accountType: account.type, addressType: .shielded)
        case .unified:
            return try await ZcashAdapter.firstUnifiedAddress(accountType: account.type)
        }
    }

    /// The running wallet's transparent address; a wallet without one (a viewing key without the transparent
    /// component) delivers to the account's derived address instead of its receive address.
    public func swapExistingDestinationAddress(token _: Token, adapter: IAdapter) -> SwapExistingDestination? {
        guard let adapter = adapter as? ZcashAdapter else {
            return nil
        }

        if let tAddress = adapter.tAddress?.stringEncoded {
            return .address(tAddress)
        }

        return .unavailable
    }

    /// The running wallet's unified address with the named receivers (cached, see `ZcashSwapAddresses`), else the
    /// account's default unified address when `allowGenerated`: never a Sapling address, which a unified-rule route
    /// refuses.
    public func swapAddress(token: Token, account: Account, receivers: [String], allowGenerated: Bool) async throws -> SwapBuiltAddress? {
        guard token.blockchainType == .zcash else {
            return nil
        }

        if adapterManager.adapter(for: token) is ZcashAdapter {
            let address = try await ZcashSwapAddresses.unifiedAddress(token: token, receivers: receivers.compactMap { ZcashReceiver(rawValue: $0) })
            return SwapBuiltAddress(address: address, existing: true)
        }

        guard allowGenerated else {
            return nil
        }

        let address = try await ZcashAdapter.firstUnifiedAddress(accountType: account.type)
        return SwapBuiltAddress(address: address, existing: false)
    }

    public func swapRecipientDescription(blockchainType: BlockchainType, address: String) -> SwapRecipientDescription? {
        guard blockchainType == .zcash else {
            return nil
        }

        return ZcashRecipientDescriber.describe(address)
    }
}
