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

    /// The account's own post-quantum address, nil when the account has none (a view-only account) or the
    /// wallet cannot be read.
    static func ownAddress(synchronizer: Synchronizer, accountId: AccountUUID) async -> String? {
        try? await synchronizer.quantumSafeAddress(accountUUID: accountId).stringEncoded
    }

    /// The recipients a sent transaction paid. A payment that spends post-quantum coins returns its change to
    /// the account's own post-quantum address, and the SDK reports that output as an addressed recipient, not
    /// as change. It is dropped when the transaction also paid another address, so the history names the payee.
    static func paidRecipients(_ recipients: [TransactionRecipient], ownAddress: String?, isSent: Bool) -> [TransactionRecipient] {
        guard isSent, let ownAddress else {
            return recipients
        }
        let paid = recipients.filter { $0.address != ownAddress }
        return paid.contains(where: \.hasAddress) ? paid : recipients
    }

    /// What arrived at the account's own post-quantum address in a sent transaction that paid no other address:
    /// a transfer to oneself. The SDK reports it as a move only when no post-quantum coin was spent; one that
    /// also spends such a coin (the form offers them) is the same operation to the user. Nil for anything else.
    static func selfTransferValue(_ outputs: [(recipient: TransactionRecipient, value: Zatoshi)], ownAddress: String?, isSent: Bool) -> Zatoshi? {
        guard isSent, let ownAddress else {
            return nil
        }
        let addressed = outputs.filter(\.recipient.hasAddress)
        guard !addressed.isEmpty, addressed.allSatisfy({ $0.recipient.address == ownAddress }) else {
            return nil
        }
        return addressed.reduce(Zatoshi.zero) { $0 + $1.value }
    }
}
