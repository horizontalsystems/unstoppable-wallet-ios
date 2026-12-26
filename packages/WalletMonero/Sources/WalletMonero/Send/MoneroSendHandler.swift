import Combine
import Foundation
import MarketKit
import MoneroKit
import WalletCore

class MoneroSendHandler: SendHandler {
    override class func instance(sendData: WalletCore.SendData) -> ISendHandler? {
        guard let payload = sendData.moneroPayload else { return nil }
        return instance(token: payload.token, amount: payload.amount, address: payload.address, memo: payload.memo, selectedKeyImages: payload.selectedKeyImages)
    }

    private let token: Token
    private let initialAdapter: MoneroAdapter
    private let amount: MoneroSendAmount
    private let address: String
    private let memo: String?
    private let selectedKeyImages: [String]?

    private let session: MoneroPreparedSendSession
    private let refreshSubject = PassthroughSubject<Void, Never>()

    init(token: Token, adapter: MoneroAdapter, amount: MoneroSendAmount, address: String, memo: String?, selectedKeyImages: [String]?) {
        self.token = token
        initialAdapter = adapter
        self.amount = amount
        self.address = address
        self.memo = memo
        self.selectedKeyImages = selectedKeyImages

        // Looked up for every build: a node switch while the screen is open replaces the adapter it was opened with.
        session = MoneroPreparedSendSession {
            adapter.current(adapterManager: MoneroPlugin.shared.adapterManager)
        }

        super.init()

        session.onRefreshNeeded = { [weak self] in
            self?.refreshSubject.send()
        }
    }

    /// The screen is gone without a send: the transaction prepared for it is freed.
    deinit {
        session.close()
    }
}

extension MoneroSendHandler {
    /// Looked up on every use: a node switch while the screen is open replaces the adapter it was opened with.
    private var adapter: MoneroAdapter {
        initialAdapter.current(adapterManager: MoneroPlugin.shared.adapterManager)
    }
}

extension MoneroSendHandler: ISendHandler {
    var baseToken: MarketKit.Token {
        token
    }

    /// How long the screen waits before it loads again (`MoneroPreparedSendSession.reloadInterval`). The screen asks
    /// after every load, and the first time that starts the build: no time passes then until the next load, which is a
    /// silent one, so the screen keeps the estimate and the slide while it waits for the build. A flow that wraps this
    /// handler to preview a deposit never asks, and builds nothing for its previews.
    var expirationDuration: Int? {
        session.reloadInterval
    }

    /// Fires when a slide sent nothing and the screen has to load again: the transaction it showed was out of date,
    /// or the one it waited for could not be built.
    var refreshPublisher: AnyPublisher<Void, Never>? {
        refreshSubject.eraseToAnyPublisher()
    }

    /// The first load of a priority returns the wallet's fee estimate. An exact amount can be confirmed on that
    /// estimate: the slide then waits for the build and sends its transaction. A send of everything cannot, since its
    /// amount is what the fee leaves. The screen loads again at once (`expirationDuration`), and that load waits for
    /// the build and returns the built transaction: its fee and amount are what the slide sends. The screen's
    /// periodic refresh builds again and waits for it, while the screen keeps showing the transaction built before.
    func sendData(transactionSettings: TransactionSettings?) async throws -> ISendData {
        let priority = transactionSettings?.moneroPriority
        let request = MoneroSendRequest(address: address, amount: amount, priority: priority ?? .default, memo: memo, selectedKeyImages: selectedKeyImages)

        let snapshot = await session.snapshot(request: request) {
            // An estimate that fails for a passing reason is asked again for a while. If it keeps failing the
            // request is built without it, and the confirmation waits for the build; a flow that previews without
            // building shows why there is no estimate.
            try await MoneroEstimateRetry.run {
                try await MoneroWalletOpenWait.run {
                    let current = adapter
                    let fee = try current.estimateFee(amount: amount, address: address, priority: request.priority)

                    // the balance is read after the estimate, which can wait seconds for the wallet
                    try MoneroPreparedSendRules.checkFunds(request: request, available: current.balanceData.available)

                    return fee
                }
            }
        }

        return SendData(
            token: token,
            request: request,
            coinRate: initialAdapter.coinRate,
            session: session,
            prepared: snapshot.prepared,
            transactionError: snapshot.error,
            estimatedFee: snapshot.estimatedFee,
            estimateError: snapshot.estimateError
        )
    }

    /// The screen went away while a slide was waiting for the transaction to be built: nothing is sent. A broadcast
    /// that has begun runs to its end.
    func sendScreenClosed() {
        session.close()
    }

    func send(data: ISendData) async throws {
        guard let data = data as? SendData else {
            throw SendError.invalidData
        }

        try await data.commit()
    }
}

extension MoneroSendHandler {
    class SendData: ISendData {
        let token: Token
        let request: MoneroSendRequest
        private let coinRate: Decimal
        private let session: MoneroPreparedSendSession
        /// The built transaction, nil while it is being built or when the build failed.
        let prepared: MoneroPreparedTransaction?
        /// Why the send is impossible, or its build failed.
        private let error: Error?
        /// The wallet's estimate, shown until the transaction is built.
        private let estimatedFee: Decimal?
        /// Why there is no estimate, when the request waits for its build without one.
        private let estimateError: Error?

        init(
            token: Token, request: MoneroSendRequest, coinRate: Decimal, session: MoneroPreparedSendSession, prepared: MoneroPreparedTransaction?,
            transactionError: Error?, estimatedFee: Decimal?, estimateError: Error? = nil
        ) {
            self.token = token
            self.request = request
            self.coinRate = coinRate
            self.session = session
            self.prepared = prepared
            error = transactionError
            self.estimatedFee = estimatedFee
            self.estimateError = estimateError
        }

        /// The error the confirmation shows. A missing estimate is one only while nothing builds the request: the
        /// screen has the build started at once, and shows what the build says; a flow that previews a deposit and
        /// builds nothing would otherwise show neither a fee nor a reason.
        var transactionError: Error? {
            error ?? (estimateError != nil && session.isDeferred(request: request) ? estimateError : nil)
        }

        var amount: MoneroSendAmount {
            request.amount
        }

        var address: String {
            request.address
        }

        var priority: MoneroKit.SendPriority {
            request.priority
        }

        var memo: String? {
            request.memo
        }

        /// The fee of the built transaction, or the estimate while there is none yet.
        var fee: Decimal? {
            prepared.map { Decimal($0.fee) / coinRate } ?? estimatedFee
        }

        /// Broadcasts the transaction this data shows, and returns its hashes. Data that shows the estimate of an
        /// exact amount waits for the transaction being built and broadcasts that one. The session's errors are
        /// thrown as they are: the screen presents one that sent nothing as it does any failed send, and shows one
        /// after which the transaction may be on the network in place of the confirmation.
        @discardableResult func commit() async throws -> [String] {
            guard canSend else {
                throw SendError.invalidData
            }

            if let prepared {
                return try await session.commit(shown: prepared, request: request)
            }

            return try await session.commitBuilt(request: request)
        }

        var feeData: FeeData? {
            .monero(amount: amount, address: address)
        }

        /// The built transaction can be sent, and an exact amount also before it is built, on its fee estimate: the
        /// slide then sends the transaction once it is built. A send of everything waits for it, as in the Android app:
        /// its amount is what the fee leaves, so the amount shown before the build is not the amount sent.
        var canSend: Bool {
            MoneroPreparedSendRules.canSend(amount: amount, isBuilt: prepared != nil, hasEstimate: estimatedFee != nil, hasError: transactionError != nil)
        }

        /// While there is nothing to send yet and nothing wrong (a send of everything that is being built, or no fee
        /// estimate), the screen shows a disabled button with this title in place of the slide: the host's "Send".
        var sendButtonTitle: ActionTitle? {
            transactionError == nil && !canSend ? .send : nil
        }

        var rateCoins: [Coin] {
            [token.coin]
        }

        func cautions(baseToken: Token, currency _: Currency, rates _: [String: Decimal]) -> [CautionNew] {
            guard let transactionError else {
                return []
            }

            return [MoneroSendHelper.caution(transactionError: transactionError, feeToken: baseToken)]
        }

        func feeData(feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> AmountData? {
            guard let fee else {
                return nil
            }

            return AmountData(
                appValue: AppValue(token: feeToken, value: fee),
                currencyValue: feeTokenRate.map { CurrencyValue(currency: currency, value: fee * $0) }
            )
        }

        func amountData(amountToken: Token, currency: Currency, amountTokenRate: Decimal?) -> AmountData {
            let value: Decimal

            if let prepared {
                // what the recipient gets: for a send of everything the fee is already out of it
                value = Decimal(prepared.amount) / coinRate
            } else {
                switch amount {
                case let .all(_value):
                    if let fee {
                        value = _value - fee
                    } else {
                        value = _value
                    }
                case let .value(_value):
                    value = _value
                }
            }

            return AmountData(
                appValue: AppValue(token: amountToken, value: value),
                currencyValue: amountTokenRate.map { CurrencyValue(currency: currency, value: value * $0) }
            )
        }

        func sections(baseToken _: Token, currency: Currency, rates: [String: Decimal]) -> [SendDataSection] {
            let rate = rates[token.coin.uid]
            let amountData = amountData(amountToken: token, currency: currency, amountTokenRate: rate)

            var sections = [SendDataSection]()
            sections.append(.init([
                .amount(
                    token: token,
                    appValueType: .regular(appValue: amountData.appValue),
                    currencyValue: amountData.currencyValue,
                    identifier: TestTags.confirmAmount
                ),
                .address(
                    value: address,
                    blockchainType: .monero,
                    identifier: TestTags.confirmRecipient
                ),
            ], isFlow: true))

            var fields = [SendField]()

            if let memo {
                fields.append(.simpleValue(title: .memo, value: memo))
            }

            sections.append(
                .init(fields + MoneroSendHelper.feeFields(fee: fee, feeToken: token, currency: currency, feeTokenRate: rate, priority: priority, identifier: TestTags.confirmNetworkFee), isMain: false)
            )

            return sections
        }
    }
}

extension MoneroSendHandler {
    enum SendError: Error {
        case invalidFee
        case invalidData
    }

    enum TransactionError: Error {
        case insufficientMoneroBalance(balance: Decimal)
        case noTrustline
    }
}

extension MoneroSendHandler {
    static func instance(token: Token, amount: MoneroSendAmount, address: String, memo: String?, selectedKeyImages: [String]? = nil) -> MoneroSendHandler? {
        guard let adapter = MoneroPlugin.shared.adapterManager.adapter(for: token) as? MoneroAdapter else {
            return nil
        }

        return MoneroSendHandler(
            token: token,
            adapter: adapter,
            amount: amount,
            address: address,
            memo: memo,
            selectedKeyImages: selectedKeyImages
        )
    }
}
