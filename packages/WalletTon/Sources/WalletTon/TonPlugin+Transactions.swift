import WalletCore

extension TonPlugin: TransactionPresentationCapability {
    /// One record per event, one kind per action: the first is `kind`, the rest follow on the info screen, each ending
    /// with a failed status row when the chain reports it failed. The list shows the action of a single-action event
    /// and the chain's own row for any other.
    public func summary(record: TransactionRecord) -> TransactionSummary? {
        guard let record = record as? TonTransactionRecord else {
            return nil
        }

        let kinds = record.actions.map { Self.kind(type: $0.type) }
        let failedActions = record.actions.enumerated().compactMap { index, action -> Int? in
            if case .failed = action.status {
                return index
            }
            return nil
        }
        let chainRow = TransactionSummary.Kind.unsupported(
            type: "transactions.completed".localized, chainTitle: String(localized: "transactions.ton_transaction.title", bundle: .module), memo: nil
        )

        return TransactionSummary(
            // an event with no action adds no section and no rate to the info screen; the list shows `chainRow`
            kind: kinds.first ?? .unknown(incoming: [], outgoing: []),
            fee: record.fee,
            // not consulted, as `spamAddresses` is set
            signedByAccount: false,
            notProcessed: false,
            additionalKinds: Array(kinds.dropFirst()),
            // the spam cache takes no address from a TON transaction, as before the summary
            spamAddresses: TransactionSummary.SpamAddresses(outgoing: nil, counterparties: []),
            listKind: kinds.count == 1 ? nil : chainRow,
            failedActions: Set(failedActions)
        )
    }

    private static func kind(type: TonTransactionRecord.Action.`Type`) -> TransactionSummary.Kind {
        switch type {
        case let .send(value, to, sentToSelf, comment):
            return .send(value: value, to: to, sentToSelf: sentToSelf, memo: comment)
        case let .receive(value, from, comment):
            return .receive(value: value, from: from, memo: comment)
        case let .burn(value):
            return .burn(value: value)
        case let .mint(value):
            return .mint(value: value)
        case let .swap(routerName, routerAddress, valueIn, valueOut):
            return .routedSwap(routerName: routerName, routerAddress: routerAddress, valueIn: valueIn, valueOut: valueOut)
        case let .contractDeploy(interfaces):
            return .contractDeploy(interfaces: interfaces)
        case let .contractCall(address, value, operation):
            return .valueCall(contract: address, value: value, operation: operation)
        case let .unsupported(type):
            return .unsupported(type: type, chainTitle: String(localized: "transactions.ton_transaction.title", bundle: .module), memo: nil, typeTitle: "Action")
        }
    }
}
