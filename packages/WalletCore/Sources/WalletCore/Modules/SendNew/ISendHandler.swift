import Combine
import MarketKit

public protocol ISendHandler {
    var baseToken: Token { get }
    var syncingText: String? { get }
    var expirationDuration: Int? { get }
    /// When false, a quote that reaches its `expirationDuration` is not silently re-requested;
    /// instead the screen marks it expired and waits for the user to refresh manually.
    var autoRefreshEnabled: Bool { get }
    /// A refreshed operation may change visible details. Reuse the loading state until its snapshot is ready.
    var showsRefreshProgress: Bool { get }
    var initialTransactionSettings: InitialTransactionSettings? { get }
    var menuItems: [SendMenuItem] { get }
    var refreshPublisher: AnyPublisher<Void, Never>? { get }
    func sendData(transactionSettings: TransactionSettings?) async throws -> ISendData
    /// Only an explicit user action may authenticate while preparing a refreshed operation.
    func sendData(transactionSettings: TransactionSettings?, interactive: Bool) async throws -> ISendData
    func send(data: ISendData) async throws
    /// The send screen went away while a send it started has not returned. A handler whose send has not begun to
    /// broadcast may call it off; one that is broadcasting lets it finish.
    func sendScreenClosed()
}

/// An error the handler has already surfaced to the user itself (toast, re-quote); the send screen
/// must not present its generic error sheet for it.
public protocol IHandledSendError: Error {}

/// Nothing was sent and the quote is stale: the send screen shows the description of the error in a banner, requests a fresh
/// quote and lets the user confirm again. It is looked for in `convertedError`, so a kit error can convert to one. Never for an
/// error after which the transaction may have reached the network (`Error.isMaybeSent`).
public protocol ISendRetryError: Error {}

public extension ISendHandler {
    func sendData(transactionSettings: TransactionSettings?, interactive _: Bool) async throws -> ISendData {
        try await sendData(transactionSettings: transactionSettings)
    }

    func sendScreenClosed() {}

    var syncingText: String? {
        nil
    }

    var expirationDuration: Int? {
        nil
    }

    var autoRefreshEnabled: Bool {
        true
    }

    var showsRefreshProgress: Bool {
        false
    }

    var initialTransactionSettings: InitialTransactionSettings? {
        nil
    }

    var menuItems: [SendMenuItem] {
        []
    }

    var refreshPublisher: AnyPublisher<Void, Never>? {
        nil
    }
}

public struct SendMenuItem {
    public let label: String
    public let action: () -> Void

    public init(label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }
}
