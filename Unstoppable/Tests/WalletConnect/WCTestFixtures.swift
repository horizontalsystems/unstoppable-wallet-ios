import BigInt
import Combine
import Foundation
import ReownWalletKit
import WalletConnectUtils
@testable import WalletCore

enum WCTestFixtures {
    static let topic = "aa686b420fd4a0091c750575b8888c68405159ac0bb220fb34b334f48f9f2d3f"
    static let address = "0x3f4E9c3Ac73a4cff7540293c24a3D055E03fd78d"

    static func request(method: String = "eth_sendTransaction", chainId: String = "eip155:1", params: AnyCodable = AnyCodable([String]())) throws -> Request {
        try Request(topic: topic, method: method, params: params, chainId: Blockchain(chainId)!)
    }

    static func payload(method: String = "eth_sendTransaction", kind: WCRequestPayload.Kind = .transaction, from: String? = address) throws -> WCRequestPayload {
        try WCRequestPayload(request: request(method: method), kind: kind, from: from)
    }

    static func context(payload: WCRequestPayload? = nil, verifyContext: VerifyContext? = nil, approvedAccounts: [WalletConnectUtils.Account] = []) throws -> WCVerificationContext {
        try WCVerificationContext(payload: payload ?? self.payload(), verifyContext: verifyContext, accountId: "account-1", approvedAccounts: approvedAccounts)
    }
}

/// Production tasks and the main queue write while tests poll, so all state sits behind one lock.
/// The lock is never held while a subject sends or a closure runs.
final class WCSpySignClient: IWCSignClient, @unchecked Sendable {
    struct Call: Equatable {
        let topic: String
        let requestId: RPCID
        let response: RPCResult
    }

    private struct State {
        var calls = [Call]()
        var disconnectedTopics = [String]()
        var error: Error?
        var sessions = [Session]()
        var pendingRequests = [(request: Request, context: VerifyContext?)]()
        var pendingRequestsReadCount = 0
        var pairedUris = [WalletConnectURI]()
        var pairError: Error?
        var onPair: (() -> Void)?
        var approvals = [(proposalId: String, namespaces: [String: SessionNamespace])]()
        var rejectedProposalIds = [String]()
    }

    private let lock = NSLock()
    private var state = State()

    var calls: [Call] {
        lock.withLock { state.calls }
    }

    var disconnectedTopics: [String] {
        lock.withLock { state.disconnectedTopics }
    }

    var error: Error? {
        get { lock.withLock { state.error } }
        set { lock.withLock { state.error = newValue } }
    }

    var sessions: [Session] {
        get { lock.withLock { state.sessions } }
        set { updateSessions { $0 = newValue } }
    }

    private func updateSessions(_ update: (inout [Session]) -> Void) {
        let sessions = lock.withLock {
            update(&state.sessions)
            return state.sessions
        }
        sessionsSubject.send(sessions)
    }

    let sessionsSubject = PassthroughSubject<[Session], Never>()
    let sessionUpdateSubject = PassthroughSubject<(topic: String, namespaces: [String: SessionNamespace]), Never>()
    let sessionProposalSubject = PassthroughSubject<(proposal: Session.Proposal, context: VerifyContext?), Never>()
    let sessionRequestSubject = PassthroughSubject<(request: Request, context: VerifyContext?), Never>()
    let requestExpirationSubject = PassthroughSubject<RPCID, Never>()

    var pendingRequestsReadCount: Int {
        lock.withLock { state.pendingRequestsReadCount }
    }

    var pendingRequests: [(request: Request, context: VerifyContext?)] {
        get {
            lock.withLock {
                state.pendingRequestsReadCount += 1
                return state.pendingRequests
            }
        }
        set { lock.withLock { state.pendingRequests = newValue } }
    }

    var pairedUris: [WalletConnectURI] {
        lock.withLock { state.pairedUris }
    }

    var pairError: Error? {
        get { lock.withLock { state.pairError } }
        set { lock.withLock { state.pairError = newValue } }
    }

    var onPair: (() -> Void)? {
        get { lock.withLock { state.onPair } }
        set { lock.withLock { state.onPair = newValue } }
    }

    var sessionsPublisher: AnyPublisher<[Session], Never> {
        sessionsSubject.eraseToAnyPublisher()
    }

    var sessionUpdatePublisher: AnyPublisher<(topic: String, namespaces: [String: SessionNamespace]), Never> {
        sessionUpdateSubject.eraseToAnyPublisher()
    }

    var sessionProposalPublisher: AnyPublisher<(proposal: Session.Proposal, context: VerifyContext?), Never> {
        sessionProposalSubject.eraseToAnyPublisher()
    }

    var sessionRequestPublisher: AnyPublisher<(request: Request, context: VerifyContext?), Never> {
        sessionRequestSubject.eraseToAnyPublisher()
    }

    var requestExpirationPublisher: AnyPublisher<RPCID, Never> {
        requestExpirationSubject.eraseToAnyPublisher()
    }

    var approvals: [(proposalId: String, namespaces: [String: SessionNamespace])] {
        lock.withLock { state.approvals }
    }

    var rejectedProposalIds: [String] {
        lock.withLock { state.rejectedProposalIds }
    }

    func pair(uri: WalletConnectURI) async throws {
        if let pairError {
            throw pairError
        }
        lock.withLock { state.pairedUris.append(uri) }
        onPair?()
    }

    func approve(proposalId: String, namespaces: [String: SessionNamespace]) async throws -> Session {
        if let error {
            throw error
        }
        lock.withLock { state.approvals.append((proposalId: proposalId, namespaces: namespaces)) }
        let redirect = try AppMetadata.Redirect(native: "reactapp://", universal: nil)
        let peer = AppMetadata(name: "React App", description: "", url: "https://react-app.walletconnect.com", icons: [], redirect: redirect)
        let session = Session(topic: "settled-\(proposalId)", pairingTopic: "pairing", peer: peer, requiredNamespaces: [:], namespaces: namespaces, sessionProperties: nil, scopedProperties: nil, expiryDate: Date().addingTimeInterval(3600))
        updateSessions { $0.append(session) }
        return session
    }

    func rejectSession(proposalId: String) async throws {
        lock.withLock { state.rejectedProposalIds.append(proposalId) }
    }

    func disconnect(topic: String) async throws {
        if let error {
            throw error
        }
        let sessions = lock.withLock {
            state.disconnectedTopics.append(topic)
            state.sessions.removeAll { $0.topic == topic }
            return state.sessions
        }
        sessionsSubject.send(sessions)
    }

    func respond(topic: String, requestId: RPCID, response: RPCResult) async throws {
        if let error {
            throw error
        }
        lock.withLock { state.calls.append(Call(topic: topic, requestId: requestId, response: response)) }
    }
}

extension WCTestFixtures {
    static func account(_ caip10: String) -> WalletConnectUtils.Account {
        WalletConnectUtils.Account(caip10)!
    }

    static let approvedMainnet = account("eip155:1:\(address)")
    static let approvedOptimism = account("eip155:10:\(address)")
    static let oneInchRouter = "0x1111111254EEB25477B68fb85Ed929f73A960582"
}

final class WCStubRequestPayload: WCRequestPayload, IWCTypedDataRequest {
    var stubTo: String?
    var stubValue: BigUInt?
    var stubData: Data?
    var stubMessage: Data?
    var stubSwapInfo: WCSwapInfo?
    var stubDomain: WCTypedDataDomain?
    var stubSignOnly = false

    override var isSignOnly: Bool {
        stubSignOnly
    }

    override var to: String? {
        stubTo
    }

    override var value: BigUInt? {
        stubValue
    }

    override var data: Data? {
        stubData
    }

    override var message: Data? {
        stubMessage
    }

    override var decodedSwapInfo: WCSwapInfo? {
        stubSwapInfo
    }

    var typedDataDomain: WCTypedDataDomain? {
        stubDomain
    }

    static func make(method: String = "eth_sendTransaction", chainId: String = "eip155:1", kind: WCRequestPayload.Kind = .transaction, from: String? = WCTestFixtures.address) throws -> WCStubRequestPayload {
        try WCStubRequestPayload(request: WCTestFixtures.request(method: method, chainId: chainId), kind: kind, from: from)
    }
}

final class WCStubSwapRouterProvider: IWCSwapRouterProvider {
    var routers = [String: String]()

    func routerAddress(provider _: WCSwapInfo.Provider, chainId: Blockchain) -> String? {
        routers[chainId.absoluteString]
    }
}
