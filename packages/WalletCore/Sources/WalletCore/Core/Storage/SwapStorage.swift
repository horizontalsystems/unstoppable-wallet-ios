import Foundation
import GRDB
import MarketKit

class SwapStorage {
    private let dbPool: DatabasePool
    private let marketKit: IMarketKit

    init(dbPool: DatabasePool, marketKit: IMarketKit) {
        self.dbPool = dbPool
        self.marketKit = marketKit
    }

    private func swaps(records: [SwapRecord]) throws -> [Swap] {
        let tokenQueryIds = records.map(\.tokenQueryIdIn) + records.map(\.tokenQueryIdOut)
        let tokenQueries = tokenQueryIds.compactMap { TokenQuery(id: $0) }

        let tokens = try marketKit.tokens(queries: tokenQueries)
        let tokenMap = Dictionary(tokens.map { ($0.tokenQuery.id, $0) }, uniquingKeysWith: { first, _ in first })

        return records.compactMap { record in
            guard
                let tokenIn = tokenMap[record.tokenQueryIdIn],
                let tokenOut = tokenMap[record.tokenQueryIdOut],
                let amountIn = Decimal(string: record.amountIn),
                let amountOut = Decimal(string: record.amountOut)
            else {
                return nil
            }

            return Swap(
                uid: record.uid,
                txHash: record.txHash,
                trackingHandle: record.trackingHandle,
                accountId: record.accountId,
                providerId: record.providerId,
                status: Swap.Status(rawValue: record.status) ?? .unknown,
                operation: Swap.Operation(rawValue: record.operation) ?? .swap,
                tokenIn: tokenIn,
                tokenOut: tokenOut,
                amountIn: amountIn,
                amountOut: amountOut,
                recipient: record.recipient,
                toAddress: record.toAddress,
                depositAddress: record.depositAddress,
                providerSwapId: record.providerSwapId,
                sourceAddress: record.sourceAddress,
                refundAddress: record.refundAddress,
                estimatedTime: record.estimatedTime,
                date: record.date,
                fromAsset: record.fromAsset,
                toAsset: record.toAsset,
                legs: record.legs?.map { Self.leg(record: $0) },
                outputs: record.outputs?.map { output in
                    Swap.Output(
                        index: output.index,
                        status: Swap.Status(rawValue: output.status) ?? .unknown,
                        toAddress: output.toAddress,
                        fromAmount: output.fromAmount.flatMap { Decimal(string: $0) },
                        toAmount: output.toAmount.flatMap { Decimal(string: $0) },
                        legs: output.legs.map { Self.leg(record: $0) }
                    )
                },
                pauseReason: record.pauseReason
            )
        }
    }

    private func record(swap: Swap) -> SwapRecord {
        SwapRecord(
            uid: swap.uid,
            txHash: swap.txHash,
            trackingHandle: swap.trackingHandle,
            accountId: swap.accountId,
            providerId: swap.providerId,
            status: swap.status.rawValue,
            operation: swap.operation.rawValue,
            tokenQueryIdIn: swap.tokenIn.tokenQuery.id,
            tokenQueryIdOut: swap.tokenOut.tokenQuery.id,
            amountIn: swap.amountIn.description,
            amountOut: swap.amountOut.description,
            recipient: swap.recipient,
            toAddress: swap.toAddress,
            depositAddress: swap.depositAddress,
            providerSwapId: swap.providerSwapId,
            sourceAddress: swap.sourceAddress,
            refundAddress: swap.refundAddress,
            estimatedTime: swap.estimatedTime,
            date: swap.date,
            fromAsset: swap.fromAsset,
            toAsset: swap.toAsset,
            legs: swap.legs?.map { Self.record(leg: $0) },
            outputs: swap.outputs?.map { output in
                SwapRecord.Output(
                    index: output.index,
                    status: output.status.rawValue,
                    toAddress: output.toAddress,
                    fromAmount: output.fromAmount?.description,
                    toAmount: output.toAmount?.description,
                    legs: output.legs.map { Self.record(leg: $0) }
                )
            },
            pauseReason: swap.pauseReason
        )
    }

    private static func leg(record leg: SwapRecord.Leg) -> Swap.Leg {
        Swap.Leg(
            status: Swap.Status(rawValue: leg.status) ?? .unknown,
            type: leg.type,
            chainId: leg.chainId,
            txHash: leg.txHash,
            fromAsset: leg.fromAsset,
            toAsset: leg.toAsset,
            toAddress: leg.toAddress,
            toAmount: leg.toAmount.flatMap { Decimal(string: $0) },
            outputIndex: leg.outputIndex,
            refund: leg.refund ?? false
        )
    }

    private static func record(leg: Swap.Leg) -> SwapRecord.Leg {
        SwapRecord.Leg(
            status: leg.status.rawValue,
            type: leg.type,
            chainId: leg.chainId,
            txHash: leg.txHash,
            fromAsset: leg.fromAsset,
            toAsset: leg.toAsset,
            toAddress: leg.toAddress,
            toAmount: leg.toAmount?.description,
            outputIndex: leg.outputIndex,
            refund: leg.refund
        )
    }

    private static let likeEscape = "\\"

    private static func likeEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: likeEscape, with: likeEscape + likeEscape)
            .replacingOccurrences(of: "%", with: likeEscape + "%")
            .replacingOccurrences(of: "_", with: likeEscape + "_")
    }
}

extension SwapStorage {
    func lastSwap(accountId: String) throws -> Swap? {
        let record = try dbPool.read { db in
            try SwapRecord
                .filter(SwapRecord.Columns.accountId == accountId)
                .order(SwapRecord.Columns.date.desc)
                .fetchOne(db)
        }

        guard let record else {
            return nil
        }

        return try swaps(records: [record]).first
    }

    func swaps(
        accountId: String,
        token: Token? = nil,
        blockchainType: BlockchainType? = nil,
        addresses: [String]? = nil,
        from: Date? = nil,
        operation: Swap.Operation? = nil,
        operations: [Swap.Operation]? = nil,
        limit: Int
    ) throws -> [Swap] {
        if let addresses, addresses.isEmpty {
            return []
        }

        let records = try dbPool.read { db in
            var request = SwapRecord
                .filter(SwapRecord.Columns.accountId == accountId)
                .order(SwapRecord.Columns.date.desc)

            if let tokenQueryId = token?.tokenQuery.id {
                request = request.filter(
                    SwapRecord.Columns.tokenQueryIdIn == tokenQueryId
                        || SwapRecord.Columns.tokenQueryIdOut == tokenQueryId
                )
            } else if let blockchainType {
                let pattern = Self.likeEscaped(blockchainType.uid) + "|%"
                request = request.filter(
                    SwapRecord.Columns.tokenQueryIdIn.like(pattern, escape: Self.likeEscape)
                        || SwapRecord.Columns.tokenQueryIdOut.like(pattern, escape: Self.likeEscape)
                )
            }

            if let addresses {
                let lowercased = addresses.map { $0.lowercased() }
                request = request.filter(
                    lowercased.contains(SwapRecord.Columns.recipient.lowercased)
                        || lowercased.contains(SwapRecord.Columns.toAddress.lowercased)
                        || lowercased.contains(SwapRecord.Columns.sourceAddress.lowercased)
                )
            }

            if let from {
                request = request.filter(SwapRecord.Columns.date < from)
            }

            if let operations {
                request = request.filter(operations.map(\.rawValue).contains(SwapRecord.Columns.operation))
            } else if let operation {
                request = request.filter(SwapRecord.Columns.operation == operation.rawValue)
            }

            return try request
                .limit(limit)
                .fetchAll(db)
        }

        return try swaps(records: records)
    }

    func pendingSwaps(accountId: String) throws -> [Swap] {
        let pendingStatuses = Swap.pendingStatuses.map(\.rawValue)

        let records = try dbPool.read { db in
            try SwapRecord
                .filter(SwapRecord.Columns.accountId == accountId && pendingStatuses.contains(SwapRecord.Columns.status))
                .order(SwapRecord.Columns.date.desc)
                .fetchAll(db)
        }

        return try swaps(records: records)
    }

    func save(swap: Swap) throws {
        _ = try dbPool.write { db in
            try record(swap: swap).insert(db)
        }
    }

    /// attaches the on-chain hash to a mechanism-pending swap; returns false when
    /// the handle is unknown or the hash is already set
    func setTxHash(_ txHash: String, trackingHandle: String) throws -> Bool {
        try dbPool.write { db in
            try SwapRecord
                .filter(SwapRecord.Columns.trackingHandle == trackingHandle && SwapRecord.Columns.txHash == nil)
                .updateAll(db, SwapRecord.Columns.txHash.set(to: txHash)) > 0
        }
    }

    /// releases a mechanism-pending swap whose mechanism broadcast successfully but can never yield
    /// a ref (e.g. TonKit's send returns Void): clearing the handle hands tracking to the provider
    /// by providerSwapId alone, the same way deposit-based swaps are tracked from the start.
    /// Scoped to a nil txHash so it never races a resolve() that already landed
    func clearTrackingHandle(_ trackingHandle: String) throws -> Bool {
        try dbPool.write { db in
            try SwapRecord
                .filter(SwapRecord.Columns.trackingHandle == trackingHandle && SwapRecord.Columns.txHash == nil)
                .updateAll(db, SwapRecord.Columns.trackingHandle.set(to: nil)) > 0
        }
    }

    /// the inverse of markFailed for a broadcast retry: only a failed row goes back to notStarted,
    /// so a settled or in-flight swap can never be reset
    func markNotStarted(trackingHandle: String) throws -> Bool {
        try dbPool.write { db in
            try SwapRecord
                .filter(SwapRecord.Columns.trackingHandle == trackingHandle && SwapRecord.Columns.status == Swap.Status.failed.rawValue)
                .updateAll(db, SwapRecord.Columns.status.set(to: Swap.Status.notStarted.rawValue)) > 0
        }
    }

    /// targeted status update for a swap whose mechanism reported failure; scoped to pending
    /// statuses so a settled swap can never be downgraded and a re-delivery is a no-op
    func markFailed(trackingHandle: String) throws -> Bool {
        let pendingStatuses = Swap.pendingStatuses.map(\.rawValue)

        return try dbPool.write { db in
            try SwapRecord
                .filter(SwapRecord.Columns.trackingHandle == trackingHandle && pendingStatuses.contains(SwapRecord.Columns.status))
                .updateAll(db, SwapRecord.Columns.status.set(to: Swap.Status.failed.rawValue)) > 0
        }
    }

    func swap(trackingHandle: String) throws -> Swap? {
        let record = try dbPool.read { db in
            try SwapRecord
                .filter(SwapRecord.Columns.trackingHandle == trackingHandle)
                .fetchOne(db)
        }

        guard let record else {
            return nil
        }

        return try swaps(records: [record]).first
    }

    func rawData(uid: String) throws -> String? {
        try dbPool.read { db in
            try Row.fetchOne(db, SwapRecord.filter(SwapRecord.Columns.uid == uid)).map { SwapRawData.text(row: $0) }
        }
    }
}
