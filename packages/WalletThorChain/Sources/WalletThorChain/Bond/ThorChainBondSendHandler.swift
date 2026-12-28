import Combine
import Foundation
import MarketKit
import ThorChainKit
import WalletCore

/// Signs through `ThorChainKitWrapper.send(quote:)` only, and only after the node was read again: THORNode keeps the fee
/// of a transaction it refuses, and a churn or the operator can have changed the node since the form was filled in.
final class ThorChainBondSendHandler: SendHandler, ISendHandler {
    let baseToken: Token
    private let kind: ThorChainBondSendPayload.Kind
    private let adapter: ThorChainAdapter
    private let runebond: RunebondProvider

    private let refreshSubject = PassthroughSubject<Void, Never>()
    private let lock = NSLock()
    /// The last send was refused: the next quote checks the rules first, so the screen shows why under the amount.
    private var refused = false

    override class func instance(sendData: SendData) -> ISendHandler? {
        guard let payload = sendData.thorChainBondPayload,
              let adapter = ThorChainPlugin.shared.adapterManager.adapter(for: payload.token) as? ThorChainAdapter,
              adapter.bondingSupported
        else {
            return nil
        }

        return ThorChainBondSendHandler(token: payload.token, kind: payload.kind, adapter: adapter, runebond: ThorChainPlugin.shared.runebond)
    }

    init(token: Token, kind: ThorChainBondSendPayload.Kind, adapter: ThorChainAdapter, runebond: RunebondProvider) {
        baseToken = token
        self.kind = kind
        self.adapter = adapter
        self.runebond = runebond
    }

    /// As for a plain THORChain send: a quote takes many requests, and the fee is a network constant.
    var expirationDuration: Int? {
        60
    }

    var refreshPublisher: AnyPublisher<Void, Never>? {
        refreshSubject.eraseToAnyPublisher()
    }

    func sendData(transactionSettings _: TransactionSettings?) async throws -> ISendData {
        do {
            if lock.withLock({ refused }) {
                try await checkRules()
                lock.withLock { refused = false }
            }

            return try await ThorChainBondSendData(token: baseToken, kind: kind, quote: quote(), transactionError: nil)
        } catch {
            return ThorChainBondSendData(token: baseToken, kind: kind, quote: nil, transactionError: error)
        }
    }

    func send(data: ISendData) async throws {
        guard let quote = (data as? ThorChainBondSendData)?.quote else {
            throw ThorChainSendHelper.Error.invalidData
        }

        do {
            try await checkRules()
        } catch {
            lock.withLock { refused = true }
            refreshSubject.send()
            throw error
        }

        try Task.checkCancellation()
        let submission = try await adapter.thorChainKitWrapper.send(quote: quote)

        if case .whitelistRequest = kind {
            // also when the outcome is unknown: the account's history has the request from here on
            runebond.notifyRequestSent()
        }

        switch submission.state {
        case .checkTxAccepted: ()
        case .unknown: throw ThorChainBondMaybeSentError()
        }
    }

    private func quote() async throws -> ThorChainKit.SendQuote {
        let wrapper = adapter.thorChainKitWrapper
        let network = wrapper.thorChainKit.network
        let decimals = baseToken.decimals

        switch kind {
        case let .bond(nodeAddress, amount):
            return try await wrapper.bondQuote(
                node: ThorChainKit.Address(nodeAddress, network: network),
                amount: ThorChainBondAmounts.baseUnits(amount, decimals: decimals)
            )
        case let .unbond(nodeAddress, amount, shownBond):
            return try await wrapper.unbondQuote(
                node: ThorChainKit.Address(nodeAddress, network: network),
                amount: ThorChainBondRules.unbondUnits(amount: amount, wholeBond: shownBond != nil, decimals: decimals)
            )
        case let .whitelistRequest(_, memo, cost):
            return try await wrapper.quote(
                to: ThorChainKit.Address(RunebondConfig.address, network: network),
                amount: .exact(ThorChainBondAmounts.baseUnits(cost, decimals: decimals)),
                memo: memo,
                denom: network.nativeDenom
            )
        }
    }

    /// Reads the node again and throws when the chain would refuse the transaction, the whole bond is no longer the one the
    /// user saw, or the request is no longer needed.
    private func checkRules() async throws {
        switch kind {
        case let .bond(nodeAddress, amount):
            try await checkRules(action: .bond, nodeAddress: nodeAddress, amount: amount)
        case let .unbond(nodeAddress, amount, shownBond):
            try await checkRules(action: .unbond, nodeAddress: nodeAddress, amount: amount, shownBond: shownBond)
        case let .whitelistRequest(nodeAddress, _, cost):
            try await checkWhitelistRules(nodeAddress: nodeAddress, cost: cost)
        }
    }

    /// A request is paid for and not refunded: it is not sent when the node lists the account already, or when an earlier
    /// one to the node may still be answered: a recent one of this wallet, or any that RUNEBond reports as pending.
    private func checkWhitelistRules(nodeAddress: String, cost: Decimal) async throws {
        let sentBefore = try? adapter.sentWhitelistRequests()
        let pending = try await adapter.hasPendingWhitelistRequest(nodeAddress: nodeAddress, runebond: runebond, refresh: true, beforeSend: true)

        // after RUNEBond, which can take many seconds: the operator may have listed the account meanwhile
        guard let node = try await freshNode(address: nodeAddress) else {
            throw refusal(.notANode)
        }

        // last, with nothing to wait for from here to the signing: another send may have overtaken this one
        let sentMeanwhile = WhitelistRequestRules.mayBeSentBetween(
            before: sentBefore, after: try? adapter.sentWhitelistRequests(), nodeAddress: nodeAddress
        )
        let error = WhitelistRequestRules.error(
            amount: nil, minBond: 0, spendable: adapter.availableBalance, cost: cost + adapter.fee, whitelisted: node.canBond,
            pending: pending || sentMeanwhile, decimals: baseToken.decimals
        )

        if let error {
            throw WhitelistRequestRefused(error: error, decimals: baseToken.decimals)
        }
    }

    private func checkRules(action: ThorChainBondAction, nodeAddress: String, amount: Decimal, shownBond: Decimal? = nil) async throws {
        let node = try await freshNode(address: nodeAddress)
        let error = ThorChainBondRules.error(
            action: action,
            nodeState: node == nil ? .notANode : .loaded,
            node: node,
            unsettled: adapter.mayHaveUnsettledBond(nodeAddress: nodeAddress),
            amount: amount,
            spendable: adapter.availableBalance,
            fee: adapter.fee,
            storedBond: nil,
            shownBond: shownBond,
            decimals: baseToken.decimals
        )

        if let error {
            throw refusal(error)
        }
    }

    private func freshNode(address: String) async throws -> ThorChainNode? {
        do {
            return try await adapter.bondNode(address: address)
        } catch {
            try Task.checkCancellation()
            throw refusal(.nodeUnavailable)
        }
    }

    private func refusal(_ error: ThorChainBondError) -> ThorChainBondRefused {
        ThorChainBondRefused(error: error, decimals: baseToken.decimals)
    }
}
