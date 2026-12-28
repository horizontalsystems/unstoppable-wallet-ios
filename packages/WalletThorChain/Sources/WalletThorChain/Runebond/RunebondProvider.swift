import Combine
import Foundation

/// RUNEBond's listed nodes, and the whitelist requests and rewards of an address. Answers are kept for a short while, so
/// moving between the bonding screens does not ask again.
public actor RunebondProvider {
    private static let listingTtl: TimeInterval = 10 * 60
    private static let addressTtl: TimeInterval = 60
    private static let requestsLimit = 200
    private static let tooManyRequests = 429
    private static let defaultRetryAfter = 60
    private static let maxRetryAfter = 3600

    private let api: IRunebondApi
    private let now: @Sendable () -> Date

    private let configCache = Cache<RunebondConfigResponse>()
    private let nodesCache = Cache<[RunebondNode]>()
    private var requestsCaches = [String: Cache<[WhitelistRequest]>]()
    private var rewardsCaches = [String: Cache<RunebondRewards>]()
    /// The time before which RUNEBond asked not to be called again.
    private var blockedUntil = Date.distantPast

    private nonisolated(unsafe) let requestsChangedSubject = PassthroughSubject<Void, Never>()

    init(api: IRunebondApi, now: @escaping @Sendable () -> Date = { Date() }) {
        self.api = api
        self.now = now
    }

    /// The stored answer while it is fresh, otherwise a new one. While RUNEBond must not be asked, an old answer is better
    /// than none. Callers that ask while a request is under way share it: it goes on when one of them is cancelled, and no
    /// second one can finish out of order.
    private func value<Value: Sendable>(_ cache: Cache<Value>, ttl: TimeInterval, refresh: Bool, fetch: @escaping () async throws -> Value) async throws -> Value {
        if let stored = cache.value, !refresh, now().timeIntervalSince(cache.fetchedAt) < ttl {
            return stored
        }

        if let task = cache.task {
            return try await task.value
        }

        guard now() >= blockedUntil else {
            return try storedOrLimited(cache)
        }

        let task = Task { try await load(cache, fetch: fetch) }
        cache.task = task
        return try await task.value
    }

    private func load<Value: Sendable>(_ cache: Cache<Value>, fetch: () async throws -> Value) async throws -> Value {
        defer { cache.task = nil }

        do {
            let value = try await fetch()
            cache.value = value
            cache.fetchedAt = now()
            return value
        } catch let error as RunebondHttpError where error.statusCode == Self.tooManyRequests {
            let seconds = min(max(error.retryAfter ?? Self.defaultRetryAfter, 1), Self.maxRetryAfter)
            // two answers can come at once: the longer wait stands
            blockedUntil = max(blockedUntil, now().addingTimeInterval(TimeInterval(seconds)))
            return try storedOrLimited(cache)
        }
    }

    private func storedOrLimited<Value>(_ cache: Cache<Value>) throws -> Value {
        guard let stored = cache.value else {
            throw RunebondError.rateLimited
        }

        return stored
    }

    private final class Cache<Value> {
        var value: Value?
        var fetchedAt = Date.distantPast
        var task: Task<Value, Error>?
    }
}

public extension RunebondProvider {
    /// Emits when a whitelist request was sent from this device, on the thread of the send.
    nonisolated var requestsChangedPublisher: AnyPublisher<Void, Never> {
        requestsChangedSubject.eraseToAnyPublisher()
    }

    internal nonisolated func notifyRequestSent() {
        requestsChangedSubject.send()
    }

    /// While RUNEBond cannot be reached, fails (5xx) or limits its calls (429), its last readable answer stands in, or the
    /// published terms when it has given none. Throws when the answer, new or last, names another address than its known one
    /// or a cost above what a request may take, when a new one cannot be read, or when RUNEBond refuses to give one (any
    /// other status): no form opens on such an answer; one already open keeps the terms it showed.
    func config() async throws -> RunebondConfig {
        let response: RunebondConfigResponse

        do {
            response = try await value(configCache, ttl: Self.listingTtl, refresh: false) { [api] in try await api.config() }
        } catch {
            try Task.checkCancellation()

            if error is DecodingError {
                throw RunebondError.untrustedConfig
            }

            // a 429 does not get here: `load` turns it into the stored answer or `rateLimited`
            if let error = error as? RunebondHttpError, !(500 ..< 600).contains(error.statusCode) {
                throw RunebondError.untrustedConfig
            }

            guard let stored = configCache.value else {
                return .default
            }

            response = stored
        }

        guard let config = RunebondMapper.config(response) else {
            throw RunebondError.untrustedConfig
        }

        return config
    }

    func listedNodes(refresh: Bool = false) async throws -> [RunebondNode] {
        try await value(nodesCache, ttl: Self.listingTtl, refresh: refresh) { [api] in
            guard let nodes = try await RunebondMapper.nodes(api.listedNodes()) else {
                throw RunebondError.invalidResponse
            }

            return nodes
        }
    }

    internal func whitelistRequests(address: String, sent: [SentWhitelistRequest], refresh: Bool = false) async throws -> [WhitelistRequest] {
        let cache = requestsCaches[address] ?? Cache()
        requestsCaches[address] = cache

        let reported = try await value(cache, ttl: Self.addressTtl, refresh: refresh) { [api] in
            guard let requests = try await RunebondMapper.requests(address: address, response: api.whitelistRequests(address: address, limit: Self.requestsLimit)) else {
                throw RunebondError.invalidResponse
            }

            return requests
        }

        return RunebondRequests.merge(reported: reported, sent: sent, now: now())
    }

    internal func rewards(address: String, refresh: Bool = false) async throws -> RunebondRewards {
        let cache = rewardsCaches[address] ?? Cache()
        rewardsCaches[address] = cache

        return try await value(cache, ttl: Self.addressTtl, refresh: refresh) { [api] in
            // the totals cover all time whatever the series length, so the shortest series is asked for
            let total = try await api.rewards(address: address, churns: 1, limit: 1)
            let byNode = try await api.rewardsByNode(address: address, churns: 1)

            guard let rewards = RunebondMapper.rewards(address: address, total: total, byNode: byNode) else {
                throw RunebondError.invalidResponse
            }

            return rewards
        }
    }
}
