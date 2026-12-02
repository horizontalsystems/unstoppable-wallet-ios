import Combine
import Foundation
import ReownWalletKit
import WalletConnectUtils
@testable import WalletCore

/// The parts of the app tests' WalletConnect fixtures the Solana suites use.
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

enum WCChainSupportFixtures {
    static let walletAccount = WalletCore.Account(
        id: "account-1", level: 0, name: "Test",
        type: .mnemonic(words: Array(repeating: "abandon", count: 11) + ["about"], salt: "", bip39Compliant: true),
        origin: .restored, backedUp: true, fileBackedUp: false
    )
}

final class WCSpySignClient: IWCSignClient {
    struct Call: Equatable {
        let topic: String
        let requestId: RPCID
        let response: RPCResult
    }

    private(set) var calls = [Call]()
    var error: Error?

    var sessions = [Session]()

    var sessionsPublisher: AnyPublisher<[Session], Never> {
        Empty().eraseToAnyPublisher()
    }

    var sessionUpdatePublisher: AnyPublisher<(topic: String, namespaces: [String: SessionNamespace]), Never> {
        Empty().eraseToAnyPublisher()
    }

    var sessionProposalPublisher: AnyPublisher<(proposal: Session.Proposal, context: VerifyContext?), Never> {
        Empty().eraseToAnyPublisher()
    }

    var sessionRequestPublisher: AnyPublisher<(request: Request, context: VerifyContext?), Never> {
        Empty().eraseToAnyPublisher()
    }

    var requestExpirationPublisher: AnyPublisher<RPCID, Never> {
        Empty().eraseToAnyPublisher()
    }

    var pendingRequests: [(request: Request, context: VerifyContext?)] {
        []
    }

    func pair(uri _: WalletConnectURI) async throws {}

    func approve(proposalId _: String, namespaces _: [String: SessionNamespace]) async throws -> Session {
        throw CancellationError()
    }

    func rejectSession(proposalId _: String) async throws {}

    func disconnect(topic _: String) async throws {}

    func respond(topic: String, requestId: RPCID, response: RPCResult) async throws {
        if let error {
            throw error
        }
        calls.append(Call(topic: topic, requestId: requestId, response: response))
    }
}
