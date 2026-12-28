import Alamofire
import Foundation
import HsToolKit
import WalletCore

/// RUNEBond integrators API (https://runebond.com/docs/integrators-api/). Read-only: whatever changes state is a THORChain
/// transaction signed in the wallet.
protocol IRunebondApi: Sendable {
    func config() async throws -> RunebondConfigResponse
    func listedNodes() async throws -> RunebondListedNodesResponse
    func whitelistRequests(address: String, limit: Int) async throws -> RunebondWhitelistRequestsResponse
    func rewards(address: String, churns: Int, limit: Int) async throws -> RunebondRewardsResponse
    func rewardsByNode(address: String, churns: Int) async throws -> RunebondRewardsByNodeResponse
}

struct RunebondHttpError: Error {
    let statusCode: Int
    /// The seconds of the `Retry-After` header, when it gives any.
    let retryAfter: Int?
}

// Every field is optional and checked in `RunebondMapper`, so a missing one drops its entry instead of the whole answer. So
// does a field of another type in the lists of nodes. The config and the whitelist requests fail as a whole on one: they
// decide what is paid, and a request left out could be one that is still waiting.

struct RunebondConfigResponse: Decodable, Sendable {
    let listingAddress: String?
    let listingMinAmount: String?
    let whitelistRequestExpiryDays: Int?
}

struct RunebondListedNodesResponse: Decodable, Sendable {
    let nodes: [Node?]?

    struct Node: Decodable, Sendable {
        let nodeAddress: String?
        let name: String?
        let description: String?
        let logoUrl: String?
        let profileUrl: String?
        let minBond: String?
        let targetTotalBond: String?
        let feeBps: Int?
    }

    private enum CodingKeys: CodingKey {
        case nodes
    }
}

extension RunebondListedNodesResponse {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        nodes = try container.decodeReadableEntries(forKey: .nodes)
    }
}

struct RunebondWhitelistRequestsResponse: Decodable, Sendable {
    let address: String?
    let requests: [Request?]?

    struct Request: Decodable, Sendable {
        let nodeAddress: String?
        let providerAddress: String?
        let intendedBond: String?
        let status: String?
        let requestedAt: String?
        let txId: String?
        let expiresAt: String?
    }
}

struct RunebondRewardsResponse: Decodable, Sendable {
    let address: String?
    let totals: Totals?

    struct Totals: Decodable, Sendable {
        let totalPaid: String?
    }
}

struct RunebondRewardsByNodeResponse: Decodable, Sendable {
    let address: String?
    let nodes: [Node?]?

    struct Node: Decodable, Sendable {
        let nodeAddress: String?
        let totalPaid: String?
    }

    private enum CodingKeys: CodingKey {
        case address
        case nodes
    }
}

extension RunebondRewardsByNodeResponse {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        address = try container.decodeIfPresent(String.self, forKey: .address)
        nodes = try container.decodeReadableEntries(forKey: .nodes)
    }
}

/// nil when the entry cannot be decoded, so that it does not fail the list it is in.
private struct ReadableEntry<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    func decodeReadableEntries<Value: Decodable>(forKey key: Key) throws -> [Value?]? {
        try decodeIfPresent([ReadableEntry<Value>?].self, forKey: key)?.map { $0?.value }
    }
}

/// Goes to the Alamofire session directly, as `NetworkManager.fetch` exposes no response headers.
final class RunebondApi: @unchecked Sendable {
    private static let host = "integrators.runebond.com"
    private static let timeout: TimeInterval = 30

    private let networkManager: NetworkManager
    private let headers: HTTPHeaders

    init(networkManager: NetworkManager, apiKey: String?) {
        self.networkManager = networkManager
        headers = apiKey.map { HTTPHeaders([HTTPHeader(name: "x-api-key", value: $0)]) } ?? HTTPHeaders()
    }

    private func fetch<Response: Decodable & Sendable>(_ path: String, parameters: Parameters = [:]) async throws -> Response {
        // the key and the account's address go to RUNEBond's host only, also when it redirects
        let redirector = Redirector(behavior: .modify { _, request, _ in
            request.url?.scheme == "https" && request.url?.host == Self.host ? request : nil
        })

        let response = await networkManager.session
            .request("https://\(Self.host)/v1/\(path)", parameters: parameters, encoding: URLEncoding.queryString, headers: headers) { request in
                request.timeoutInterval = Self.timeout
            }
            .redirect(using: redirector)
            // an empty answer is one that cannot be decoded, not a failure to reach RUNEBond
            .serializingData(automaticallyCancelling: true, emptyResponseCodes: Set(200 ..< 300))
            .response

        if let httpResponse = response.response, !(200 ..< 300).contains(httpResponse.statusCode) {
            throw RunebondHttpError(statusCode: httpResponse.statusCode, retryAfter: httpResponse.headers.value(for: "Retry-After").flatMap { Int($0) })
        }

        return try JSONDecoder().decode(Response.self, from: response.result.get())
    }
}

extension RunebondApi: IRunebondApi {
    func config() async throws -> RunebondConfigResponse {
        try await fetch("runebond/config")
    }

    func listedNodes() async throws -> RunebondListedNodesResponse {
        try await fetch("runebond/listed-nodes")
    }

    func whitelistRequests(address: String, limit: Int) async throws -> RunebondWhitelistRequestsResponse {
        try await fetch("bond-providers/\(address)/whitelist-requests", parameters: ["limit": limit])
    }

    func rewards(address: String, churns: Int, limit: Int) async throws -> RunebondRewardsResponse {
        try await fetch("bond-providers/\(address)/rewards", parameters: ["churns": churns, "limit": limit])
    }

    func rewardsByNode(address: String, churns: Int) async throws -> RunebondRewardsByNodeResponse {
        try await fetch("bond-providers/\(address)/rewards/by-node", parameters: ["churns": churns])
    }
}
