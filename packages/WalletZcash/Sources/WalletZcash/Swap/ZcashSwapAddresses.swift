import Foundation
import MarketKit
import WalletCore
import ZODLSwiftWalletSDK

extension ZcashReceiver {
    var receiverType: ReceiverType {
        switch self {
        case .orchard: .orchard
        case .sapling: .sapling
        case .transparent: .p2pkh
        }
    }
}

/// The account's unified addresses a swap names, each kept until the account's ZEC deposit is sent.
enum ZcashSwapAddresses {
    private static let lock = NSLock()

    static func forgetUnifiedAddresses() {
        guard let accountId = ZcashPlugin.shared.accountManager.activeAccount?.id else {
            return
        }

        lock.withLock {
            unifiedAddresses = unifiedAddresses.filter { $0.key.accountId != accountId }
        }
    }

    private struct UnifiedAddressKey: Hashable {
        let accountId: String
        let receivers: Set<ZcashReceiver>
    }

    private static var unifiedAddresses = [UnifiedAddressKey: String]()

    /// The account's unified address built from the receivers a route's `addressRules` name (a destination,
    /// refund or source for a unified-rule route). The SDK stores a fresh diversified address on every call, and a
    /// confirmation re-previews every 15 s, so one address is kept per account and receiver set until the ZEC deposit
    /// is sent (the Zcash broadcaster and send handler forget it): every re-preview of one operation names the same
    /// address. No fallback: without the adapter there is nothing to build from.
    static func unifiedAddress(token: Token, receivers: [ZcashReceiver]) async throws -> String {
        guard let account = ZcashPlugin.shared.accountManager.activeAccount else {
            throw ZcashSwapError.noActiveAccount
        }

        let key = UnifiedAddressKey(accountId: account.id, receivers: Set(receivers))

        if let cached = lock.withLock({ unifiedAddresses[key] }) {
            return cached
        }

        guard let adapter = ZcashPlugin.shared.adapterManager.adapter(for: token) as? ZcashAdapter,
              let address = try await adapter.getCustomUnifiedAddress(receivers: Set(receivers.map(\.receiverType)))?.stringEncoded
        else {
            throw ZcashSwapError.noDestinationAddress
        }

        return lock.withLock {
            if let existing = unifiedAddresses[key] {
                return existing
            }
            unifiedAddresses[key] = address
            return address
        }
    }
}
