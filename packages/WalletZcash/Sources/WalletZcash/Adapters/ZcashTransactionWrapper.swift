import Foundation
import HsExtensions
import WalletCore
import ZODLSwiftWalletSDK

class ZcashTransactionWrapper {
    let raw: Data?
    let transactionHash: String
    let transactionIndex: Int
    let recipients: [TransactionRecipient]
    let isSentTransaction: Bool
    let shieldDirection: Direction?
    let expiryHeight: Int?
    let minedHeight: Int?
    let timestamp: TimeInterval
    let value: Zatoshi
    let totalSpent: Zatoshi?
    let totalReceived: Zatoshi?
    let fee: Zatoshi?
    let memo: String?
    let failed: Bool
    /// A ZIP 318 (Orchard to Ironwood) migration transaction, as the SDK classifies it from the transaction itself
    let isMigration: Bool
    /// The value a migration transfer moved across pools; nil for any other transaction
    let poolCrossingValue: Zatoshi?
    /// The value that arrived at the account's own post-quantum address when the transaction moved the account's
    /// funds there; nil for any other transaction
    let quantumSafeMoveValue: Zatoshi?
    /// A payment to one of the account's own shielded addresses: its value is what the address received
    let isSentToSelf: Bool
    /// The kind of the account's address a received transaction arrived at; nil for a sent one
    let receivedAt: ZcashReceiveAddressType?
    /// The public address a received transaction was paid from; nil when it spent shielded funds only, which
    /// name no address, or its raw bytes are not loaded yet
    let senderAddress: String?

    var recipientAddress: String? {
        recipients
            .filter(\.hasAddress)
            .first?
            .address
    }

    /// `quantumSafeSelfTransfer` is what a sent transaction delivered to the account's own post-quantum address
    /// when it paid no other address; see `ZcashQuantumSafe.selfTransferValue`.
    init?(
        accountId: AccountUUID, tx: ZcashTransaction.Overview, memo: String?, recipients: [TransactionRecipient],
        quantumSafeSelfTransfer: Zatoshi? = nil, senderAddress: String? = nil, receivedAt: ZcashReceiveAddressType? = nil,
        addressedOutputs: [(value: Zatoshi, isTransparent: Bool)] = [], lastBlockHeight: Int, scannedHeight: Int
    ) {
//        ZcashTransactionWrapper.printTransaction(tx: tx, recipients: recipients)

        raw = tx.raw
        transactionHash = tx.rawID.hs.reversedHex
        transactionIndex = tx.index ?? 0
        self.recipients = recipients
        self.senderAddress = senderAddress
        self.receivedAt = receivedAt
        isSentTransaction = tx.isSentTransaction
        minedHeight = tx.minedHeight
        expiryHeight = tx.expiryHeight
        // Expiry is judged against the fully scanned height: a tx mined in a block the wallet has not
        // scanned yet must not read as failed just because the chain tip passed its expiry height.
        let sdkState = tx.getState(for: lastBlockHeight, scannedHeight: scannedHeight)
        failed = sdkState == .expired
        // RESEARCH SHIM: upstream Overview has no createdAt (HS delta, replayed in step 3).
        timestamp = tx.blockTime ?? Date().timeIntervalSince1970
        totalSpent = tx.totalSpent
        totalReceived = tx.totalReceived

        // The SDK asks to present a move ahead of what `zip318Kind` and `poolCrossingValue` say about it
        let quantumSafeMove = Self.quantumSafeMove(sdkMove: tx.quantumSafeMove, selfTransfer: quantumSafeSelfTransfer, value: tx.value, fee: tx.fee)
        quantumSafeMoveValue = quantumSafeMove
        isMigration = quantumSafeMove == nil && Self.isMigration(kind: tx.zip318Kind, poolCrossingValue: tx.poolCrossingValue)
        poolCrossingValue = tx.poolCrossingValue

        let recipientsAllInternal = !recipients.isEmpty && recipients.allSatisfy { recipient in
            if case let .internalAccount(accountUUID) = recipient {
                return accountUUID == accountId
            }
            return false
        }
        let internalTransaction = Self.isInternalTransfer(
            isSentTransaction: tx.isSentTransaction,
            value: tx.value,
            fee: tx.fee,
            totalSpent: tx.totalSpent,
            totalReceived: tx.totalReceived,
            recipientsAllInternal: recipientsAllInternal
        )

        var sentToSelf = false
        if let quantumSafeMove {
            // The account's funds left for its own public post-quantum address: its balance changed by the fee
            // only, so the moved amount is the one to show. Until the move has its own record it reads as the
            // internal operation that makes funds public.
            shieldDirection = .unshield
            fee = tx.fee
            value = quantumSafeMove
        } else if tx.isShielding || internalTransaction {
            // shield or only internal (expect unshield)
            shieldDirection = tx.isShielding ? .shield : .unshield

            if let spent = tx.totalSpent, let received = tx.totalReceived {
                fee = spent - received
                value = received
            } else {
                fee = tx.fee
                value = tx.value
            }
        } else if let own = Self.ownTransfer(isSentTransaction: tx.isSentTransaction, value: tx.value, fee: tx.fee, addressedOutputs: addressedOutputs) {
            // The account paid an address of its own and lost the fee only, so the amount is what arrived there.
            // At a transparent address the funds left the shielded pools; at a shielded one they stayed private.
            shieldDirection = own.transparent > .zero ? .unshield : nil
            fee = tx.fee
            value = own.transparent > .zero ? own.transparent : own.total
            sentToSelf = own.transparent == .zero
        } else {
            shieldDirection = nil
            fee = tx.fee
            value = tx.value
        }
        isSentToSelf = sentToSelf

        self.memo = memo
    }

    static func printTransaction(tx: ZcashTransaction.Overview, recipients: [TransactionRecipient]) {
        print("========== TRANSACTION =============")
        print("= acc: \(tx.accountUUID.encodedString)")
        print("= index: \(tx.index ?? -1)")
        print("= id: \(tx.rawID.hs.reversedHex)")
        print("= raw: \(tx.raw.encodedString.prefix(20))...")
        print("= time: \(Date(timeIntervalSince1970: tx.blockTime ?? 0))")
        print("= memoCount: \(tx.memoCount)")
        print("= sentNoteCount: \(tx.sentNoteCount)")
        print("= receivedNoteCount: \(tx.receivedNoteCount)")
        print("= isExpiredUmined: \(tx.isExpiredUmined?.description ?? "N/A")")
        print("-------------------------------------")
        print("= value: \((tx.value).decimalValue.decimalValue)")
        print("= isSent: \(tx.isSentTransaction)")
        print("= isShielding: \(tx.isShielding)")
        print("= hasChange: \(tx.hasChange)")
        print("= total Spent: \((tx.totalSpent ?? .zero).decimalValue.decimalValue)")
        print("= total Received: \((tx.totalReceived ?? .zero).decimalValue.decimalValue)")
        print("= total Received: \((tx.totalReceived ?? .zero).decimalValue.decimalValue)")
        print("= fee: \((tx.fee ?? .zero).decimalValue.decimalValue)")
        print("-----------Recipients----------------")
        for recipient in recipients {
            switch recipient {
            case let .address(recipient): print("- Address: \(recipient.stringEncoded)")
            case let .internalAccount(accountId): print("- InternalAcc: \(accountId.encodedString)")
            }
        }
        print("=====================================")
    }
}

extension ZcashTransactionWrapper: Comparable {
    static func < (lhs: ZcashTransactionWrapper, rhs: ZcashTransactionWrapper) -> Bool {
        guard lhs.timestamp == rhs.timestamp else {
            return lhs.timestamp > rhs.timestamp
        }
        guard lhs.transactionIndex == rhs.transactionIndex else {
            return lhs.transactionIndex > rhs.transactionIndex
        }

        return lhs.transactionHash > rhs.transactionHash
    }

    static func == (lhs: ZcashTransactionWrapper, rhs: ZcashTransactionWrapper) -> Bool {
        lhs.transactionHash == rhs.transactionHash
    }
}

extension ZcashTransactionWrapper: Hashable {
    func hash(into hasher: inout Hasher) {
        hasher.combine(transactionHash)
    }
}

extension ZcashTransactionWrapper {
    enum Direction {
        case shield, unshield
    }

    /// A migration is a transaction ZIP 318 classes as one (`preparation`, `transfer`), or any transfer of the
    /// account's own funds from one shielded pool to another: the wallet's first migrations sent the whole
    /// Orchard balance to itself in one transaction, which crosses pools but does not conform to ZIP 318.
    /// `notClassified` is the absence of a decision, not a "no".
    static func isMigration(kind: ZcashTransaction.Overview.ZIP318Kind, poolCrossingValue: Zatoshi? = nil) -> Bool {
        switch kind {
        case .preparation, .transfer: return true
        default: return (poolCrossingValue ?? .zero) > .zero
        }
    }

    /// A move between the account's own pools costs it exactly the fee. A payment out costs more, so a payment made on
    /// another device — whose external recipient this wallet may not have decrypted yet, leaving only the change in
    /// sight — stays a payment instead of turning into an unshield whose "fee" is the whole payment.
    /// The SDK's move, or a transfer to the account's own post-quantum address that cost the account its fee only.
    static func quantumSafeMove(sdkMove: Zatoshi?, selfTransfer: Zatoshi?, value: Zatoshi, fee: Zatoshi?) -> Zatoshi? {
        if let sdkMove {
            return sdkMove
        }
        guard let selfTransfer, let fee, value == Zatoshi(-fee.amount) else {
            return nil
        }
        return selfTransfer
    }

    struct OwnTransfer: Equatable {
        /// What arrived at the account's own addresses the transaction names
        let total: Zatoshi
        /// The part of it that arrived at transparent addresses
        let transparent: Zatoshi
    }

    /// A payment to the account's own address. The wallet's addresses change, so the address is not compared:
    /// a transaction that cost the account its fee only returned everything else to the account, and an output
    /// that names an address is a payment, not change. A payment to anyone else costs more than the fee.
    static func ownTransfer(
        isSentTransaction: Bool, value: Zatoshi, fee: Zatoshi?, addressedOutputs: [(value: Zatoshi, isTransparent: Bool)]
    ) -> OwnTransfer? {
        guard isSentTransaction, let fee, value == Zatoshi(-fee.amount) else {
            return nil
        }
        let total = addressedOutputs.reduce(Zatoshi.zero) { $0 + $1.value }
        guard total > .zero else {
            return nil
        }
        let transparent = addressedOutputs.filter(\.isTransparent).reduce(Zatoshi.zero) { $0 + $1.value }
        return OwnTransfer(total: total, transparent: transparent)
    }

    static func isInternalTransfer(
        isSentTransaction: Bool,
        value: Zatoshi,
        fee: Zatoshi?,
        totalSpent: Zatoshi?,
        totalReceived: Zatoshi?,
        recipientsAllInternal: Bool
    ) -> Bool {
        guard isSentTransaction, recipientsAllInternal, let fee,
              (totalSpent ?? .zero) > .zero, (totalReceived ?? .zero) > .zero
        else {
            return false
        }

        return value == Zatoshi(-fee.amount)
    }

    var description: String {
        "TX(Zcash) === hash:\(transactionHash) : \(recipientAddress?.prefix(6) ?? "N/A") : \(transactionIndex) height: \(minedHeight?.description ?? "N/A") timestamp \(timestamp.description)"
    }
}
