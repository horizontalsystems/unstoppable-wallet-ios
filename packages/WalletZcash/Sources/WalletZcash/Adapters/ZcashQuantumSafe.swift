import Foundation
@_spi(QuantumSafe) import ZODLSwiftWalletSDK

/// The SDK's Quantum Safe API is a draft behind `@_spi(QuantumSafe)`. This file is the only place that
/// imports it, so a change of that API touches one file.
///
/// Quantum Safe (post-quantum transparent) funds are public on the blockchain, like any transparent
/// funds. They are not part of `AccountBalance.unshielded` and shielding never spends them.
struct ZcashQuantumSafeBalance: Equatable {
    static let zero = ZcashQuantumSafeBalance(spendable: .zero, changePending: .zero, valuePending: .zero)

    /// What a payment can spend now.
    let spendable: Zatoshi
    /// A move's own coin until it has the trusted confirmations.
    let changePending: Zatoshi
    /// A received coin until it has the untrusted confirmations.
    let valuePending: Zatoshi

    var total: Zatoshi {
        spendable + changePending + valuePending
    }
}

extension AccountBalance {
    /// Zero while `SlipstreamSynchronizer` restores a wallet: the SDK then reports the whole balance,
    /// post-quantum coins included, in one shielded pool.
    var quantumSafe: ZcashQuantumSafeBalance {
        ZcashQuantumSafeBalance(
            spendable: quantumSafeBalance.spendableValue,
            changePending: quantumSafeBalance.changePendingConfirmation,
            valuePending: quantumSafeBalance.valuePendingSpendability
        )
    }
}

extension ZcashTransaction.Overview {
    /// The value that arrived at the account's own post-quantum address when the transaction moved the
    /// account's funds there and paid nothing but the fee; nil for any other transaction.
    var quantumSafeMove: Zatoshi? {
        quantumSafeMoveValue
    }
}

enum ZcashQuantumSafe {
    /// A recipient paid through a post-quantum transparent output: a unified address with a post-quantum
    /// receiver and no Orchard or Sapling one. Such a payment is public and cannot carry a memo.
    static func isPostQuantumTransparent(_ recipient: Recipient, networkType: NetworkType) -> Bool {
        DerivationTool(networkType: networkType).isPostQuantumTransparentAddress(recipient)
    }

    static func isPostQuantumTransparent(address: String, networkType: NetworkType = ZcashAdapter.networkType) -> Bool {
        guard let recipient = try? Recipient(address, network: networkType) else {
            return false
        }
        return isPostQuantumTransparent(recipient, networkType: networkType)
    }
}
