import Combine
import Foundation
import HsExtensions
import MarketKit

public class SendViewModel: ObservableObject {
    private let autoRefreshDuration: Double = 20

    private let currencyManager = Core.shared.currencyManager
    private let marketKit = Core.shared.marketKit
    private let appManager = Core.shared.appManager
    private let recentAddressManager = Core.shared.recentAddressManager

    private var syncTask: AnyTask?
    // a refresh the user asked for may wait on authentication; a background one does not replace it
    private var interactiveSync = false
    private var ratesCancellable: AnyCancellable?
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?

    public let handler: ISendHandler?
    public let transactionService: ITransactionService?
    public let currency: Currency

    /// The recipient saved to the recent addresses after a successful send, with the chain it is on
    private let recentAddress: (address: String, blockchainType: BlockchainType)?

    @Published public var rates = [String: Decimal]()

    @Published public var sendData: ISendData?

    /// A live send owns the screen: the quote-expiry timer is stopped so it can't swap the
    /// send button for "Refresh" mid-send (a mid-send "Refresh" would allow a second committed
    /// quote and a concurrent second execution). Any sync already in flight is
    /// cancelled with it: it would otherwise land and overwrite `sendData`/`state` mid-send,
    /// re-quoting under the running execution. On failure the expiry clock resumes from the
    /// ORIGINAL deadline, so an already-stale quote expires immediately; success dismisses
    /// the screen.
    @Published public internal(set) var sending = false {
        didSet {
            if sending {
                stopAutoQuoting()
                syncTask = nil
            } else if oldValue {
                // A sync dropped under the send (below) left `state` at .syncing with nothing in flight.
                if state.isSyncing, syncTask == nil {
                    sync(silent: true)
                }
                autoQuoteIfRequired()
            }
        }
    }

    @Published var transactionSettingsModified = false

    /// Set when a send failed with an error after which the transaction may still have reached the network
    /// (`Error.isMaybeSent`). From then on the screen shows it and nothing else: no send reaches the handler and no
    /// re-quote runs, so the same payment cannot be sent twice from this screen.
    ///
    /// A screen built on this view model must hide its Refresh or retry action while this is set (as `RegularSendView`
    /// and `MultiSwapSendView` do): `sync()` does nothing then, so the action would do nothing either.
    @Published public private(set) var maybeSentError: Error?

    /// Set when a non-auto-refreshing quote (a swap) reaches its expiration. The UI swaps the
    /// send action for a "Refresh" button; cleared on every state change (a fresh sync clears it).
    @Published public var expired = false

    private var nextRefreshTime: Double?

    private let errorSubject = PassthroughSubject<String, Never>()
    private let retrySubject = PassthroughSubject<String, Never>()

    @Published public var state: State = .syncing {
        didSet {
            timer?.invalidate()
            nextRefreshTime = nil
            expired = false

            if case .success = state {
                let duration = handler?.expirationDuration.map { Double($0) } ?? autoRefreshDuration
                nextRefreshTime = Date().timeIntervalSince1970 + duration

                timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                    self?.onExpiration()
                }
            }
        }
    }

    /// A successful send saves `address` to the recent addresses under `addressBlockchainType`, the chain the recipient
    /// is on (for CrossPay the destination token's, not the paid ZEC). Only a caller that passes both saves: the
    /// Enter Address flows do, a confirmation that merely shows the address (Stable, a resend) does not
    public init(sendData: SendData, address: String? = nil, addressBlockchainType: BlockchainType? = nil, feePriority: FeePriority? = nil) {
        handler = SendHandlerFactory.handler(sendData: sendData)
        currency = currencyManager.baseCurrency

        if let address, !address.isEmpty, let blockchainType = addressBlockchainType {
            recentAddress = (address: address, blockchainType: blockchainType)
        } else {
            recentAddress = nil
        }

        if let handler {
            transactionService = TransactionServiceFactory.transactionService(
                sendData: sendData,
                baseToken: handler.baseToken,
                initialTransactionSettings: handler.initialTransactionSettings,
                feePriority: feePriority ?? sendData.feePriority
            )
        } else {
            transactionService = nil
        }

        transactionService?.updatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.syncTransactionSettingsModified()
                self?.sync()
            }
            .store(in: &cancellables)

        handler?.refreshPublisher?
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.sync()
            }
            .store(in: &cancellables)

        appManager.didEnterBackgroundPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.stopAutoQuoting() }
            .store(in: &cancellables)

        appManager.willEnterForegroundPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.autoQuoteIfRequired() }
            .store(in: &cancellables)

        sync()
    }

    public var cautions: [CautionNew] {
        var cautions = transactionService?.cautions ?? []

        if let sendData, let baseToken = handler?.baseToken {
            cautions.append(contentsOf: sendData.cautions(baseToken: baseToken, currency: currency, rates: rates))
        }

        return cautions
    }

    public var canSend: Bool {
        if handler?.showsRefreshProgress == true, !state.isSuccess {
            return false
        }
        guard let sendData, sendData.canSend else {
            return false
        }

        if let service = transactionService, service.cautions.contains(where: { $0.type == .error }) {
            return false
        }

        return true
    }

    private func syncTransactionSettingsModified() {
        transactionSettingsModified = transactionService?.modified ?? false
    }

    @MainActor private func syncRates(coins: [Coin]) {
        let coinUids = Array(Set(coins)).map(\.uid)

        rates = marketKit.coinPriceMap(coinUids: coinUids, currencyCode: currency.code).mapValues { $0.value }
        ratesCancellable = marketKit.coinPriceMapPublisher(coinUids: coinUids, currencyCode: currency.code)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] rates in self?.rates = rates.mapValues { $0.value } }
    }

    @MainActor private func report(error: Error) {
        errorSubject.send(error.convertedError.smartDescription)
    }
}

public extension SendViewModel {
    var errorPublisher: AnyPublisher<String, Never> {
        errorSubject.eraseToAnyPublisher()
    }

    /// The description of an `ISendRetryError`: nothing was sent and a fresh quote is on its way.
    var retryPublisher: AnyPublisher<String, Never> {
        retrySubject.eraseToAnyPublisher()
    }

    internal func stopAutoQuoting() {
        timer?.invalidate()
    }

    internal func autoQuoteIfRequired() {
        guard !sending, maybeSentError == nil, !state.isSyncing, let nextRefreshTime else {
            return
        }

        let now = Date().timeIntervalSince1970

        if now > nextRefreshTime {
            onExpiration()
        } else {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: nextRefreshTime - now, repeats: false) { [weak self] _ in
                self?.onExpiration()
            }
        }
    }

    /// Reached when the current quote hits its expiration. Regular sends silently re-quote (fee
    /// refresh); handlers that opt out of auto-refresh (swaps) mark the quote expired instead and
    /// wait for the user to tap "Refresh".
    internal func onExpiration() {
        // Never expire under a live send — an already-armed timer can still fire after
        // `sending` flipped true (the didSet only stops FUTURE firings).
        guard !sending, maybeSentError == nil else {
            return
        }

        if handler?.autoRefreshEnabled ?? true {
            sync(silent: true)
        } else {
            expired = true
        }
    }

    func sync(silent: Bool = false, interactive: Bool = false) {
        guard let handler, maybeSentError == nil else {
            return
        }
        if handler.showsRefreshProgress, sending {
            return
        }
        if !interactive, interactiveSync {
            return
        }

        syncTask = nil
        interactiveSync = interactive

        if !state.isSyncing, !silent || handler.showsRefreshProgress {
            state = .syncing
        }

        syncTask = Task { [weak self, handler, transactionService] in
            var sendData: ISendData?
            var state: State

            do {
                try await transactionService?.sync()

                // Read on the main actor, where the transaction services commit and the UI edits them.
                let transactionSettings = await MainActor.run { transactionService?.transactionSettings }
                // a superseded sync must not reach the handler: it would make the newer one fail there
                try Task.checkCancellation()
                let _sendData = try await handler.sendData(transactionSettings: transactionSettings, interactive: interactive)

                await self?.syncRates(coins: [handler.baseToken.coin] + _sendData.rateCoins)

                sendData = _sendData
                state = .success
            } catch {
                state = .failed(error: error)
            }

            if !Task.isCancelled {
                await MainActor.run { [weak self, sendData, state] in
                    guard let self, !Task.isCancelled else {
                        return
                    }
                    interactiveSync = false
                    // A send that started while this sync was in flight owns the screen: landing now
                    // would swap the quote under it and re-arm the expiry timer. Mark the drop so the
                    // send's end can re-sync instead of leaving `state` at .syncing with nothing in flight.
                    guard !sending, maybeSentError == nil else {
                        syncTask = nil
                        return
                    }

                    self.sendData = sendData
                    self.state = state
                }
            }
        }
        .erased()
    }

    /// Main-actor isolated so the quote read and the `sending` flip happen in one turn: a silent
    /// re-preview landing in between would commit a quote other than the one on screen. The
    /// handler's send itself runs off the main actor as before.
    @MainActor func send() async throws {
        // A second slide while one is in flight is dropped here, for every handler: the quote read
        // and the flag flip below are one main-actor turn, so this check cannot interleave with them.
        // Throws (handled, so not reported) rather than returns: callers treat a normal return as a
        // successful send. Kept outside the `do` so the in-flight send's `sending` flag is not reset.
        guard !sending else { throw AlreadySendingError() }
        // After a send that may have reached the network, every later send ends with the same error.
        if let maybeSentError {
            throw maybeSentError
        }

        if handler?.showsRefreshProgress == true, !canSend {
            throw SendError.noSendData
        }

        do {
            guard let handler else {
                throw SendError.noHandler
            }

            guard let sendData else {
                throw SendError.noSendData
            }

            sending = true

            _ = try await handler.send(data: sendData)

            // dated here, at send success; written off the main thread, and not cancelled when the screen closes on
            // success
            if let recentAddress {
                recentAddressManager.saveInBackground(address: recentAddress.address, blockchainType: recentAddress.blockchainType)
            }
        } catch {
            if error.isMaybeSent {
                // Set before `sending` turns false, whose didSet would otherwise re-quote. The screen body shows the
                // error in place of the quote, so it is not reported again as an unexpected error.
                let shown = error.convertedError
                maybeSentError = shown
                stopAutoQuoting()
                syncTask = nil
                sending = false
                state = .failed(error: shown)
                throw error
            }

            sending = false
            if error.convertedError is ISendRetryError {
                sync()
                retrySubject.send(error.convertedError.smartDescription)
            } else if !(error is IHandledSendError) {
                report(error: error)
            }
            throw error
        }
    }
}

extension SendViewModel {
    public enum State {
        case syncing
        case success
        case failed(error: Error)

        public var isSyncing: Bool {
            switch self {
            case .syncing: return true
            default: return false
            }
        }

        public var isSuccess: Bool {
            switch self {
            case .success: return true
            default: return false
            }
        }
    }

    enum SendError: Error {
        case noHandler
        case noSendData
    }

    struct AlreadySendingError: IHandledSendError {}
}
