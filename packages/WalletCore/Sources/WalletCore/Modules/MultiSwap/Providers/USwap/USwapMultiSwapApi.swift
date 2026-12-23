import Alamofire
import Foundation
import HsToolKit
import ObjectMapper

public final class USwapMultiSwapApi {
    /// Amounts arrive as decimal strings on the amount fields but as bare JSON numbers on
    /// providerErrors.minimumAmount/maximumAmount, so both representations are accepted.
    static let decimalTransform = TransformOf<Decimal, Any>(
        fromJSON: { value in
            switch value {
            case let value as String: return Decimal(string: value)
            case let value as NSNumber: return Decimal(string: value.stringValue)
            default: return nil
            }
        },
        toJSON: { value in
            value?.description
        }
    )

    /// Server timestamps (`expiresAt`) are millisecond epochs.
    static let millisecondsDateTransform = TransformOf<Date, Any>(
        fromJSON: { value in
            let milliseconds: Double? = switch value {
            case let value as NSNumber: value.doubleValue
            case let value as String: Double(value)
            default: nil
            }
            return milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) }
        },
        toJSON: { value in
            value.map { $0.timeIntervalSince1970 * 1000 }
        }
    )

    /// `/rate` fans out to every eligible provider; the server's own budget is 12 s per provider / 15 s
    /// overall, so the request waits a little longer than that before giving up.
    static let rateTimeout: TimeInterval = 30

    private let baseURL: URL
    let headers: HTTPHeaders?
    let networkManager: NetworkManager

    private let sessionLock = NSLock()
    private var _sessionId: String?

    public init(baseURL: URL, apiKey: String?, networkManager: NetworkManager) {
        self.baseURL = baseURL
        self.networkManager = networkManager
        headers = apiKey.map { HTTPHeaders([HTTPHeader(name: "x-api-key", value: $0)]) }
    }

    /// The `X-Session-Id` sent on rate / preview / commit / signed / track: a UUID generated when the swap
    /// screen opens and replaced after a swap, so support can line up the quotes the user compared with
    /// the swap made. Never changes a response. Written from the main thread, read from request tasks.
    public var sessionId: String? {
        get { sessionLock.withLock { _sessionId } }
        set { sessionLock.withLock { _sessionId = newValue } }
    }

    /// The API-key headers plus the session header when a session is open.
    var sessionHeaders: HTTPHeaders? {
        guard let sessionId else {
            return headers
        }

        var result = headers ?? HTTPHeaders()
        result.add(name: "X-Session-Id", value: sessionId)
        return result
    }

    /// `GET /v3/tokens/all` with `If-None-Match`: the body is several hundred KB and changes only on a
    /// server restart, so a matching ETag answers 304 and the stored catalog stands. The only call in
    /// this class that goes to the Alamofire session directly: `NetworkManager.fetch` exposes neither
    /// response headers nor a 304.
    public func allTokens(etag: String?) async throws -> CatalogResponse {
        var requestHeaders = headers ?? HTTPHeaders()
        if let etag {
            requestHeaders.add(name: "If-None-Match", value: etag)
        }

        let response = await networkManager.session
            .request(endpoint("tokens/all"), method: .get, headers: requestHeaders) { request in
                // our own conditional request: the URL cache must not answer it, or the 304 never reaches us
                request.cachePolicy = .reloadIgnoringLocalCacheData
            }
            .validate(statusCode: Array(200 ..< 300) + [304])
            .serializingData(automaticallyCancelling: true, emptyResponseCodes: [204, 205, 304])
            .response

        switch response.result {
        case let .success(data):
            if response.response?.statusCode == 304 {
                return .notModified
            }

            let json = try JSONSerialization.jsonObject(with: data, options: .allowFragments)
            let tokens = try Mapper<CatalogTokenResponse>().mapArray(JSONObject: json)
            let newEtag = response.response?.headers.value(for: "ETag")

            return .tokens(tokens.map(\.token), etag: newEtag)
        case let .failure(error):
            throw error
        }
    }

    public func checkAddresses(_ request: CheckAddressesRequest) async throws -> Bool? {
        let response: CheckAddressesResponse = try await networkManager.fetch(
            url: endpoint("check-addresses"),
            parameters: request.parameters,
            headers: headers
        )

        return response.passedAmlCheck
    }

    public func rate(_ request: RateRequest) async throws -> RateResult {
        let json = try await networkManager.fetchJson(
            url: endpoint("rate"),
            method: .post,
            parameters: request.parameters,
            encoding: JSONEncoding.default,
            headers: sessionHeaders,
            timeout: Self.rateTimeout
        )
        let response = try RateResponse(JSONObject: json)

        return RateResult(
            quotes: response.routes.map(\.quote),
            providerErrors: response.providerErrors.map(\.providerError)
        )
    }

    /// No side effects: builds the route and returns it with a `previewToken` (no `uuid`). For transfer
    /// providers the response carries no `execution` yet, only an optional `stubDepositAddress`.
    public func preview(_ request: SwapRequest) async throws -> SwapResponse {
        let response: SwapResponseMapping = try await networkManager.fetch(
            url: endpoint("preview"),
            method: .post,
            parameters: request.parameters,
            encoding: JSONEncoding.default,
            headers: sessionHeaders
        )

        return response.response
    }

    /// The only call with side effects: creates the order for a previewed route. A non-2xx answer is
    /// rethrown as the raw network error (`commitError(networkError:)` turns it into a `CommitError`);
    /// a 2xx whose `status` is not `ok` or that carries no `uuid` is a failed commit too and throws
    /// `CommitError` directly. No retry semantics: the caller previews again.
    public func commit(_ request: CommitRequest) async throws -> CommitResponse {
        let response: CommitResponseMapping = try await networkManager.fetch(
            url: endpoint("commit"),
            method: .post,
            parameters: request.parameters,
            encoding: JSONEncoding.default,
            headers: sessionHeaders
        )

        let commit = response.response

        guard commit.status == "ok", let uuid = commit.uuid, !uuid.isEmpty else {
            throw CommitError(httpStatus: nil, status: commit.status, reason: nil, providerError: nil)
        }

        return commit
    }

    /// Reports the inbound tx hash of a committed swap (after broadcast). Re-sending the same hash is a
    /// no-op; a different one replaces it while nothing is observed yet.
    public func signed(_ request: SignedRequest) async throws -> SignedResponse {
        let response: SignedResponseMapping = try await networkManager.fetch(
            url: endpoint("signed"),
            method: .post,
            parameters: request.parameters,
            encoding: JSONEncoding.default,
            headers: sessionHeaders
        )

        return response.response
    }

    func track(_ request: TrackRequest) async throws -> TrackResponse {
        let response: TrackResponseMapping = try await networkManager.fetch(
            url: endpoint(request.path),
            method: .post,
            parameters: request.parameters,
            encoding: JSONEncoding.default,
            headers: sessionHeaders
        )

        return response.response
    }

    func endpoint(_ path: String) -> String {
        baseURL.appendingPathComponent(path).absoluteString
    }
}

public extension USwapMultiSwapApi {
    /// `GET /v3/check-addresses?addresses=<csv>&amlProviderId=<id>`: the route's `amlProviderId` is
    /// passed verbatim; which AML provider a route gets is the server's decision.
    struct CheckAddressesRequest {
        public let addresses: [String]
        public let amlProviderId: String

        public init(addresses: [String], amlProviderId: String) {
            self.addresses = addresses
            self.amlProviderId = amlProviderId
        }

        var parameters: Parameters {
            ["addresses": addresses.joined(separator: ","), "amlProviderId": amlProviderId]
        }
    }

    /// One `GET /v3/tokens/all` row. `address` is nil on a native coin; `providerIds` names the providers
    /// with a token list that quote the asset (absent -> `[]`).
    struct CatalogToken: Equatable {
        public let identifier: String
        public let address: String?
        public let chain: String
        public let chainId: String
        public let coingeckoId: String?
        public let decimals: Int
        public let logoURI: String?
        public let name: String
        public let shortCode: String?
        public let ticker: String
        public let providerIds: [String]

        public init(
            identifier: String,
            address: String?,
            chain: String,
            chainId: String,
            coingeckoId: String? = nil,
            decimals: Int = 0,
            logoURI: String? = nil,
            name: String = "",
            shortCode: String? = nil,
            ticker: String = "",
            providerIds: [String] = []
        ) {
            self.identifier = identifier
            self.address = address
            self.chain = chain
            self.chainId = chainId
            self.coingeckoId = coingeckoId
            self.decimals = decimals
            self.logoURI = logoURI
            self.name = name
            self.shortCode = shortCode
            self.ticker = ticker
            self.providerIds = providerIds
        }
    }

    /// `GET /v3/tokens/all` answered 304 (the stored catalog stands) or 200 with the list and its ETag.
    enum CatalogResponse {
        case notModified
        case tokens([CatalogToken], etag: String?)
    }

    /// /v3/rate and /v3/preview take exactly one of sellAmount / buyAmount — neither or both is a 400.
    enum AmountSpec: Equatable {
        case sell(Decimal)
        case buy(Decimal)

        public var value: Decimal {
            switch self {
            case let .sell(value), let .buy(value): return value
            }
        }

        public var isExactOutput: Bool {
            if case .buy = self {
                return true
            }
            return false
        }

        fileprivate var parameters: Parameters {
            switch self {
            case let .sell(value): return ["sellAmount": value.description]
            case let .buy(value): return ["buyAmount": value.description]
            }
        }
    }

    /// `/v3/rate`. `providers` narrows the fan-out and is sent only when non-empty; without it the server
    /// picks every provider that can serve the pair. `privacy` is the list of privacy levels to include
    /// (`none`, `basic`, ...); nil leaves every level in. `chainId` is always sent when known.
    struct RateRequest {
        public let sellAsset: String
        public let buyAsset: String
        public let amount: AmountSpec
        public let slippage: Decimal
        public let chainId: String?
        public let providerIds: [String]
        public let privacy: [String]?

        public init(
            sellAsset: String,
            buyAsset: String,
            amount: AmountSpec,
            slippage: Decimal,
            chainId: String?,
            providerIds: [String] = [],
            privacy: [String]? = nil
        ) {
            self.sellAsset = sellAsset
            self.buyAsset = buyAsset
            self.amount = amount
            self.slippage = slippage
            self.chainId = chainId
            self.providerIds = providerIds
            self.privacy = privacy
        }

        public init(
            sellAsset: String,
            buyAsset: String,
            sellAmount: Decimal,
            slippage: Decimal,
            chainId: String?,
            providerIds: [String] = [],
            privacy: [String]? = nil
        ) {
            self.init(
                sellAsset: sellAsset,
                buyAsset: buyAsset,
                amount: .sell(sellAmount),
                slippage: slippage,
                chainId: chainId,
                providerIds: providerIds,
                privacy: privacy
            )
        }

        var parameters: Parameters {
            var parameters: Parameters = [
                "sellAsset": sellAsset,
                "buyAsset": buyAsset,
                "slippage": slippage,
            ]

            parameters.merge(amount.parameters) { _, new in new }

            if !providerIds.isEmpty {
                parameters["providers"] = providerIds
            }
            if let privacy {
                parameters["privacy"] = privacy
            }
            if let chainId {
                parameters["chainId"] = chainId
            }
            return parameters
        }
    }

    struct RateQuote {
        public let expectedBuyAmount: Decimal
        public let minBuyAmount: Decimal?
        public let buyAsset: String?
        public let estimatedTime: TimeInterval?
        public let approvalSpender: String?
        /// The venue (`providers[0]`); a `/v3` route carries exactly one.
        public let providerId: String
        // In exact-output mode this is the answer: the amount to deposit, carrying the slippage
        // buffer over `minSellAmount`.
        public let sellAmount: Decimal?
        public let minSellAmount: Decimal?
        public let exactOutput: Bool
        /// Present on a route with `ZEC.ZEC` on either side: which Zcash addresses the route takes.
        public let addressRules: ZcashAddressRules?
        /// `excellent` | `good` | `fair` for this route; `MultiSwapProviderManager` carries the same per provider.
        public let amlPolicy: String?
        /// Present only when the route has an address precheck (`GET /v3/check-addresses`).
        public let amlProviderId: String?
        /// P2P rate lock id, unused today.
        public let rateId: String?

        public init(
            expectedBuyAmount: Decimal,
            minBuyAmount: Decimal?,
            buyAsset: String?,
            estimatedTime: TimeInterval?,
            approvalSpender: String?,
            providerId: String = "",
            sellAmount: Decimal? = nil,
            minSellAmount: Decimal? = nil,
            exactOutput: Bool = false,
            addressRules: ZcashAddressRules? = nil,
            amlPolicy: String? = nil,
            amlProviderId: String? = nil,
            rateId: String? = nil
        ) {
            self.expectedBuyAmount = expectedBuyAmount
            self.minBuyAmount = minBuyAmount
            self.buyAsset = buyAsset
            self.estimatedTime = estimatedTime
            self.approvalSpender = approvalSpender
            self.providerId = providerId
            self.sellAmount = sellAmount
            self.minSellAmount = minSellAmount
            self.exactOutput = exactOutput
            self.addressRules = addressRules
            self.amlPolicy = amlPolicy
            self.amlProviderId = amlProviderId
            self.rateId = rateId
        }
    }

    /// Which Zcash addresses a route takes, per address it needs (`destination` when the buy side is ZEC,
    /// `refund` and `source` when the sell side is). The rule for each: `unified` present -> send a
    /// unified address built from `receivers` (carrying at least one of `requiresOneOf`); otherwise a
    /// transparent one. `source.sameAsRefund` -> `sourceAddress` must equal `refundAddress` or be omitted.
    struct ZcashAddressRules: Equatable {
        public struct Unified: Equatable {
            public let receivers: [String]
            public let requiresOneOf: [String]

            public init(receivers: [String], requiresOneOf: [String]) {
                self.receivers = receivers
                self.requiresOneOf = requiresOneOf
            }
        }

        public struct Rule: Equatable {
            public let unified: Unified?
            public let transparent: Bool
            public let tex: Bool
            public let sameAsRefund: Bool

            public init(unified: Unified?, transparent: Bool = true, tex: Bool = false, sameAsRefund: Bool = false) {
                self.unified = unified
                self.transparent = transparent
                self.tex = tex
                self.sameAsRefund = sameAsRefund
            }
        }

        public let destination: Rule?
        public let refund: Rule?
        public let source: Rule?

        public init(destination: Rule?, refund: Rule?, source: Rule?) {
            self.destination = destination
            self.refund = refund
            self.source = source
        }
    }

    /// A `/v3/preview` `400 { message, field, addressRules }`: a Zcash address the route does not take.
    /// `addressRules` lets the caller re-preview once with the addresses the rules point to.
    struct PreviewAddressError: Error {
        public let message: String
        public let field: String
        public let addressRules: ZcashAddressRules?

        public init(message: String, field: String, addressRules: ZcashAddressRules?) {
            self.message = message
            self.field = field
            self.addressRules = addressRules
        }
    }

    /// Reads a preview address rejection out of a failed `/v3/preview`; nil for any other failure
    /// (including an ordinary provider error, which carries no `field`).
    static func previewAddressError(networkError: Error) -> PreviewAddressError? {
        guard let responseError = networkError as? NetworkManager.ResponseError else {
            return nil
        }

        return previewAddressError(statusCode: responseError.statusCode, json: responseError.json)
    }

    /// The body-level rule: a `400` whose body names a `field` is an address rejection; an ordinary
    /// provider error (`{ error, provider, errorCode }`) carries no `field` and is not.
    static func previewAddressError(statusCode: Int?, json: Any?) -> PreviewAddressError? {
        guard statusCode == 400,
              let json = json as? [String: Any],
              let field = json["field"] as? String, !field.isEmpty
        else {
            return nil
        }

        let message = (json["message"] as? String) ?? (json["error"] as? String) ?? field
        let addressRules = (json["addressRules"] as? [String: Any]).flatMap { Mapper<ZcashAddressRulesResponse>().map(JSON: $0) }?.rules

        return PreviewAddressError(message: message, field: field, addressRules: addressRules)
    }

    struct ProviderError {
        // Tracking / diagnostics only — never shown in the UI.
        public let providerId: String
        public let message: String?
        public let errorCode: String?
        public let minimumAmount: Decimal?
        public let maximumAmount: Decimal?

        public init(providerId: String, message: String?, errorCode: String?, minimumAmount: Decimal?, maximumAmount: Decimal?) {
            self.providerId = providerId
            self.message = message
            self.errorCode = errorCode
            self.minimumAmount = minimumAmount
            self.maximumAmount = maximumAmount
        }

        /// `403 { errorCode: "addressBlacklisted" }` on `/preview` or `/commit`: a source, destination or
        /// refund address is blacklisted. The server's `message` is the one surface shown to the user.
        public var isAddressBlacklisted: Bool {
            errorCode == Self.addressBlacklistedCode
        }

        static let addressBlacklistedCode = "addressBlacklisted"
    }

    struct RateResult {
        public let quotes: [RateQuote]
        public let providerErrors: [ProviderError]

        public init(quotes: [RateQuote], providerErrors: [ProviderError]) {
            self.quotes = quotes
            self.providerErrors = providerErrors
        }
    }

    /// A failed /v3/rate answers 200 with `{ routes, providerErrors }`; a failed /v3/preview (and a
    /// `provider_error` /v3/commit) answers a non-2xx with the provider error *itself* as the body —
    /// `{ error, provider, errorCode?, minimumAmount?, maximumAmount? }`, the same field set. Parsing it here keeps
    /// both surfaces on one wire mapping, and hands the caller only structured fields, never the body.
    ///
    /// Explicitly internal despite the public extension: the only caller is PrivateSendService, in this
    /// module — the same reason `track(_:)` is left internal in the class body above.
    internal static func providerError(networkError: Error) -> ProviderError? {
        guard let responseError = networkError as? NetworkManager.ResponseError,
              let json = responseError.json as? [String: Any],
              // Mapper.map(JSON:) is not throwing for any BaseMappable flavour — it reports failure as
              // nil — so there is nothing here to `try`.
              let response = Mapper<ProviderErrorResponse>().map(JSON: json)
        else {
            return nil
        }

        // A body with none of the provider-error markers is some other failure wearing the same
        // envelope (an auth rejection, a proxy page). Reporting nil lets the caller fall back on the
        // status code instead of inventing a route-level reason from it.
        guard response.errorCode != nil || response.minimumAmount != nil || response.maximumAmount != nil else {
            return nil
        }

        return response.providerError
    }

    /// A refused /v3/rate may also answer a non-2xx carrying the same { routes, providerErrors } envelope
    internal static func rateProviderErrors(json: Any?) -> [ProviderError] {
        guard let json = json as? [String: Any], let response = Mapper<RateResponse>().map(JSON: json) else {
            return []
        }

        return response.providerErrors.map(\.providerError)
    }

    /// The outcome of a failed /v3/commit. `status` is the server's discriminator
    /// (in_progress | refresh_required | rate_changed | provider_error) when the body carried one; nil
    /// for a transport failure, a 2xx that was not `ok`, or an unrecognisable body. Never retried.
    struct CommitError: Error {
        public let httpStatus: Int?
        public let status: String?
        public let reason: String?
        public let providerError: ProviderError?

        public init(httpStatus: Int?, status: String?, reason: String?, providerError: ProviderError?) {
            self.httpStatus = httpStatus
            self.status = status
            self.reason = reason
            self.providerError = providerError
        }

        /// A `403 addressBlacklisted` commit: the server's text (`reason`) is shown, nothing is signed.
        public var isAddressBlacklisted: Bool {
            providerError?.isAddressBlacklisted ?? false
        }
    }

    /// Turns whatever `commit(_:)` threw into a `CommitError`: parses the non-2xx body
    /// (`{ status, reason | error | message, provider?, errorCode?, ... }`) and falls back to the HTTP
    /// status alone when the body is unusable. A `CommitError` passes through unchanged.
    internal static func commitError(networkError: Error) -> CommitError {
        if let commitError = networkError as? CommitError {
            return commitError
        }

        guard let responseError = networkError as? NetworkManager.ResponseError else {
            return CommitError(httpStatus: nil, status: nil, reason: nil, providerError: nil)
        }

        let json = responseError.json as? [String: Any]
        let status = json?["status"] as? String
        let reason = (json?["reason"] as? String) ?? (json?["error"] as? String) ?? (json?["message"] as? String)

        // `provider_error` carries the provider refusal as the body even without the marker fields
        // `providerError(networkError:)` insists on, so it is mapped unconditionally there.
        let providerError: ProviderError? = if status == "provider_error" {
            json.flatMap { Mapper<ProviderErrorResponse>().map(JSON: $0) }?.providerError
        } else {
            providerError(networkError: networkError)
        }

        return CommitError(
            httpStatus: responseError.statusCode,
            status: status,
            reason: reason,
            providerError: providerError
        )
    }

    /// The user's fee setting for the sell chain, sent with the preview so the returned transaction is
    /// already priced as it will be signed. Must match the sell asset's chain (otherwise a 400), so the
    /// caller only builds it for EVM and the UTXO chains the server lists; Solana sends none.
    enum NetworkFee: Equatable {
        case legacy(gasPrice: String) // wei, decimal string
        case eip1559(maxFeePerGas: String, maxPriorityFeePerGas: String) // wei, decimal strings
        case utxo(feeRate: Int) // sat/vB

        var parameters: Parameters {
            switch self {
            case let .legacy(gasPrice):
                return ["kind": "legacy", "gasPrice": gasPrice]
            case let .eip1559(maxFeePerGas, maxPriorityFeePerGas):
                return ["kind": "eip1559", "maxFeePerGas": maxFeePerGas, "maxPriorityFeePerGas": maxPriorityFeePerGas]
            case let .utxo(feeRate):
                return ["kind": "utxo", "feeRate": feeRate]
            }
        }
    }

    struct CommitRequest {
        public let previewToken: String

        public init(previewToken: String) {
            self.previewToken = previewToken
        }

        /// Only the token: the inbound tx hash is reported after broadcast through `signed`, never here.
        fileprivate var parameters: Parameters {
            ["previewToken": previewToken]
        }
    }

    struct CommitResponse {
        public let status: String
        public let uuid: String?
        // Transfer providers: the committed order is a fresh quote, so these may differ from the preview
        public let sellAmount: Decimal?
        public let expectedBuyAmount: Decimal?
        public let minBuyAmount: Decimal?
        public let expiresAt: Date?
        public let replayed: Bool
        // Only for transfer providers (the deposit address exists once the order does); absent when the
        // preview already carried the transaction
        public let execution: Execution?

        public init(
            status: String,
            uuid: String?,
            sellAmount: Decimal?,
            expectedBuyAmount: Decimal?,
            minBuyAmount: Decimal?,
            expiresAt: Date?,
            replayed: Bool,
            execution: Execution?
        ) {
            self.status = status
            self.uuid = uuid
            self.sellAmount = sellAmount
            self.expectedBuyAmount = expectedBuyAmount
            self.minBuyAmount = minBuyAmount
            self.expiresAt = expiresAt
            self.replayed = replayed
            self.execution = execution
        }
    }

    struct SignedRequest {
        public let uuid: String
        public let inboundTxHash: String

        public init(uuid: String, inboundTxHash: String) {
            self.uuid = uuid
            self.inboundTxHash = inboundTxHash
        }

        fileprivate var parameters: Parameters {
            ["uuid": uuid, "inboundTxHash": inboundTxHash]
        }
    }

    struct SignedResponse {
        public let uuid: String
        public let status: String
        public let hash: String?

        public init(uuid: String, status: String, hash: String?) {
            self.uuid = uuid
            self.status = status
            self.hash = hash
        }
    }

    struct SwapRequest {
        public let sellAsset: String
        public let buyAsset: String
        public let amount: AmountSpec
        public let slippage: Decimal
        public let chainId: String?
        public let providerId: String
        public let destinationAddress: String
        public let sourceAddress: String?
        public let refundAddress: String?
        public let networkFee: NetworkFee?

        public init(
            sellAsset: String,
            buyAsset: String,
            amount: AmountSpec,
            slippage: Decimal,
            chainId: String?,
            providerId: String,
            destinationAddress: String,
            sourceAddress: String?,
            refundAddress: String?,
            networkFee: NetworkFee? = nil
        ) {
            self.sellAsset = sellAsset
            self.buyAsset = buyAsset
            self.amount = amount
            self.slippage = slippage
            self.chainId = chainId
            self.providerId = providerId
            self.destinationAddress = destinationAddress
            self.sourceAddress = sourceAddress
            self.refundAddress = refundAddress
            self.networkFee = networkFee
        }

        public init(
            sellAsset: String,
            buyAsset: String,
            sellAmount: Decimal,
            slippage: Decimal,
            chainId: String?,
            providerId: String,
            destinationAddress: String,
            sourceAddress: String?,
            refundAddress: String?,
            networkFee: NetworkFee? = nil
        ) {
            self.init(
                sellAsset: sellAsset,
                buyAsset: buyAsset,
                amount: .sell(sellAmount),
                slippage: slippage,
                chainId: chainId,
                providerId: providerId,
                destinationAddress: destinationAddress,
                sourceAddress: sourceAddress,
                refundAddress: refundAddress,
                networkFee: networkFee
            )
        }

        fileprivate var parameters: Parameters {
            var parameters: Parameters = [
                "sellAsset": sellAsset,
                "buyAsset": buyAsset,
                "slippage": slippage,
                "provider": providerId,
                "destinationAddress": destinationAddress,
            ]

            parameters.merge(amount.parameters) { _, new in new }

            if let chainId {
                parameters["chainId"] = chainId
            }
            if let sourceAddress {
                parameters["sourceAddress"] = sourceAddress
            }
            if let refundAddress {
                parameters["refundAddress"] = refundAddress
            }
            if let networkFee {
                parameters["networkFee"] = networkFee.parameters
            }
            return parameters
        }
    }

    struct TrackRequest {
        public let path: String
        public let parameters: [String: Any]

        public init(path: String, parameters: [String: Any]) {
            self.path = path
            self.parameters = parameters
        }

        /// `inboundTxHash` stays in the body on purpose: the server keeps accepting it on /v3/track as a
        /// fallback for records whose hash was never reported through `signed`.
        public static func swap(
            uuid: String?,
            inboundTxHash: String?
        ) -> Self {
            var parameters = [String: Any]()
            parameters.appendNotNil(key: "uuid", uuid)
            parameters.appendNotNil(key: "inboundTxHash", inboundTxHash)

            return .init(path: "track", parameters: parameters)
        }

        /// The whole split by its `splitUuid`: the aggregate status plus every output's track body
        public static func split(
            splitUuid: String?,
            inboundTxHash: String?
        ) -> Self {
            var parameters = [String: Any]()
            parameters.appendNotNil(key: "splitUuid", splitUuid)
            parameters.appendNotNil(key: "inboundTxHash", inboundTxHash)

            return .init(path: "split/track", parameters: parameters)
        }
    }

    struct SwapResponse {
        public let expectedBuyAmount: Decimal
        public let minBuyAmount: Decimal?
        public let buyAsset: String?
        public let estimatedTime: TimeInterval?
        public let execution: Execution?
        public let uuid: String?
        public let approvalSpender: String?
        public let sellAmount: Decimal?
        public let minSellAmount: Decimal?
        public let exactOutput: Bool
        /// v3 preview: opaque token to pass to `commit`; nil on a v2-style (shim) result
        public let previewToken: String?
        // v3 preview of a transfer provider: a ready-to-receive account on the sell chain to estimate the
        // network fee against. Never a destination to send to.
        public let stubDepositAddress: String?
        public let expiresAt: Date?
        /// The same object a `/v3/rate` route carries, on a preview with `ZEC.ZEC` on either side.
        public let addressRules: ZcashAddressRules?
        /// Present only when the route has an address precheck.
        public let amlProviderId: String?

        public init(
            expectedBuyAmount: Decimal,
            minBuyAmount: Decimal?,
            buyAsset: String?,
            estimatedTime: TimeInterval?,
            execution: Execution?,
            uuid: String?,
            approvalSpender: String?,
            sellAmount: Decimal? = nil,
            minSellAmount: Decimal? = nil,
            exactOutput: Bool = false,
            previewToken: String? = nil,
            stubDepositAddress: String? = nil,
            expiresAt: Date? = nil,
            addressRules: ZcashAddressRules? = nil,
            amlProviderId: String? = nil
        ) {
            self.expectedBuyAmount = expectedBuyAmount
            self.minBuyAmount = minBuyAmount
            self.buyAsset = buyAsset
            self.estimatedTime = estimatedTime
            self.execution = execution
            self.uuid = uuid
            self.approvalSpender = approvalSpender
            self.sellAmount = sellAmount
            self.minSellAmount = minSellAmount
            self.exactOutput = exactOutput
            self.previewToken = previewToken
            self.stubDepositAddress = stubDepositAddress
            self.expiresAt = expiresAt
            self.addressRules = addressRules
            self.amlProviderId = amlProviderId
        }

        /// The previewed route completed by its commit: the order's `uuid`, and for transfer providers
        /// the execution (deposit address) and the committed amounts, which may differ from the preview.
        public func merging(commit: CommitResponse) -> SwapResponse {
            SwapResponse(
                expectedBuyAmount: commit.expectedBuyAmount ?? expectedBuyAmount,
                minBuyAmount: commit.minBuyAmount ?? minBuyAmount,
                buyAsset: buyAsset,
                estimatedTime: estimatedTime,
                execution: commit.execution ?? execution,
                uuid: commit.uuid,
                approvalSpender: approvalSpender,
                sellAmount: commit.sellAmount ?? sellAmount,
                minSellAmount: minSellAmount,
                exactOutput: exactOutput,
                // consumed by the commit; the stub must never be mistaken for the deposit address once
                // the execution carries the real one
                previewToken: nil,
                stubDepositAddress: nil,
                expiresAt: commit.expiresAt ?? expiresAt,
                addressRules: addressRules,
                amlProviderId: amlProviderId
            )
        }
    }

    enum Attachment: Equatable {
        case text(String)
        case destinationTag(String)
        case unknown(type: String, value: String)

        public var text: String? {
            if case let .text(value) = self {
                return value
            }
            return nil
        }

        /// Nil only when the server sent no attachment: a missing key, `null`, `{}` or `""`. Anything else that
        /// cannot be read becomes `.unknown`, which every deposit builder refuses.
        init?(json: Any?) {
            switch json {
            case .none, is NSNull: return nil
            case let string as String where string.isEmpty: return nil
            case let object as [String: Any] where object.isEmpty: return nil
            default: ()
            }

            guard let json = json as? [String: Any], let type = json["type"] as? String else {
                self = .unknown(type: "malformed", value: "")
                return
            }

            let value = (json["value"] as? String) ?? (json["value"] as? NSNumber)?.stringValue ?? ""

            switch type {
            case "text": self = .text(value)
            case "destination_tag": self = .destinationTag(value)
            default: self = .unknown(type: type, value: value)
            }
        }

        /// Only a text memo can be carried by the plain deposit transactions this app builds, and
        /// only on a chain where that memo actually reaches the deposit-address owner. Anything else
        /// must fail the route rather than be dropped: the provider matches the incoming deposit to
        /// the order by this identifier, and a deposit it cannot match is typically unrecoverable.
        ///
        /// `memoType` is mandatory on purpose — it is what a caller must have decided BEFORE it can
        /// read the memo out, so no new deposit builder can forget the question. Pass the chain's
        /// BlockchainType.memoType, or the finer IPreSendHandler.memoType(address:) where the
        /// destination address is known.
        public static func memo(_ attachment: Attachment?, memoType: MemoType) throws -> String? {
            switch attachment {
            case .none: return nil
            case let .some(.text(value)):
                guard memoType.deliversAttachment else { throw AttachmentError.undeliverable }
                return value
            case .some: throw AttachmentError.unsupported
            }
        }

        /// The mirror of `memo` for the chains whose crediting identifier is a numeric field of
        /// the transaction rather than a memo (XRP's Payment.DestinationTag). A text attachment is
        /// refused here for the same reason a tag is refused above: it would have to ride a memo the
        /// provider never reads, and an unmatched deposit is typically unrecoverable.
        public static func destinationTag(_ attachment: Attachment?) throws -> UInt32? {
            switch attachment {
            case .none: return nil
            case let .some(.destinationTag(value)):
                // the wire value is a string even when the server sends a JSON number
                guard let tag = DestinationTag.parse(value) else { throw AttachmentError.outOfRange }
                return tag
            case .some: throw AttachmentError.unsupported
            }
        }

        public enum AttachmentError: Error {
            /// A destination tag or an attachment kind this app does not know how to carry.
            case unsupported
            /// A numeric identifier the chain's field cannot hold; truncating it would credit
            /// somebody else's order.
            case outOfRange
            /// A text memo the transaction could technically hold, but which would never reach the
            /// provider on this chain (local-only or encrypted on-chain).
            case undeliverable
        }
    }

    enum Execution {
        case signedTransaction(chain: String, transactions: [SignableTx], approval: Approval?)
        /// `amount` and `unsignedTx` are kept for parsing fidelity only: a transfer is always built locally with the previewed amount and is never built or signed from them.
        case transfer(chain: String, depositAddress: String, amount: Decimal?, attachment: Attachment?, unsignedTx: SignableTx?)
        /// `inboundAddress` is empty when the server names no vault (a settlement-native sell such as
        /// RUNE / CACAO / a secured asset, `delivery.kind == "cosmos_memo"`): it is then a MsgDeposit
        /// carrying the memo, with no deposit address to display or send to.
        case thorchainDeposit(chain: String, inboundAddress: String, memo: String, delivery: Delivery)
        /// A `method` this app has no builder for (e.g. `stellar_broker`, or one the server adds later):
        /// kept so the route fails with a caution instead of being mistaken for a transfer without an
        /// execution. Nothing is ever signed or sent from it.
        case unsupported(method: String, chain: String?)

        static let signedTransactionMethod = "signed_transaction"
        static let transferMethod = "transfer"
        static let thorchainDepositMethod = "thorchain_deposit"

        /// The wire `method`.
        var method: String {
            switch self {
            case .signedTransaction: Self.signedTransactionMethod
            case .transfer: Self.transferMethod
            case .thorchainDeposit: Self.thorchainDepositMethod
            case let .unsupported(method, _): method
            }
        }

        var isTransfer: Bool {
            if case .transfer = self {
                return true
            }
            return false
        }

        var isUnsupported: Bool {
            if case .unsupported = self {
                return true
            }
            return false
        }

        public var primarySignable: SignableTx? {
            switch self {
            case let .signedTransaction(_, transactions, _): transactions.first
            // a transfer is always built locally from `depositAddress` + `attachment`; the server's `unsignedTx` is never signed
            case .transfer: nil
            case let .thorchainDeposit(_, _, _, delivery): delivery.unsignedTx
            case .unsupported: nil
            }
        }

        public var depositAddress: String? {
            switch self {
            case .signedTransaction, .unsupported: nil
            case let .transfer(_, depositAddress, _, _, _): depositAddress
            case let .thorchainDeposit(_, inboundAddress, _, _): inboundAddress.isEmpty ? nil : inboundAddress
            }
        }

        public var chain: String? {
            switch self {
            case let .signedTransaction(chain, _, _): return chain
            case let .transfer(chain, _, _, _, _): return chain
            case let .thorchainDeposit(chain, _, _, _): return chain
            case let .unsupported(_, chain): return chain
            }
        }

        func depositInstruction() -> (address: String, attachment: Attachment?)? {
            switch self {
            case let .transfer(_, depositAddress, _, attachment, _):
                return (depositAddress, attachment)
            case let .thorchainDeposit(_, inboundAddress, memo, _):
                // no vault: a MsgDeposit has no deposit address
                return inboundAddress.isEmpty ? nil : (inboundAddress, .text(memo))
            case .signedTransaction, .unsupported:
                return nil
            }
        }
    }

    struct SignableTx {
        public let kind: String
        public let json: [String: Any]
        public let innerTx: Any?
        public let message: String?
        public let psbt: String?
        public let xdr: String?

        public init(kind: String, json: [String: Any], innerTx: Any?, message: String?, psbt: String?, xdr: String?) {
            self.kind = kind
            self.json = json
            self.innerTx = innerTx
            self.message = message
            self.psbt = psbt
            self.xdr = xdr
        }
    }

    struct Approval {
        public let spender: String

        public init(spender: String) {
            self.spender = spender
        }
    }

    struct Delivery {
        public let kind: String
        public let router: String?
        public let approval: Approval?
        public let shieldedMemoAddress: String?
        public let unsignedTx: SignableTx?
        /// The server sent a `router` or `shieldedMemoAddress` that is not a string: nil in that field does not mean "none".
        public let isMalformed: Bool

        public init(kind: String, router: String?, approval: Approval?, shieldedMemoAddress: String?, unsignedTx: SignableTx?, isMalformed: Bool = false) {
            self.kind = kind
            self.router = router
            self.approval = approval
            self.shieldedMemoAddress = shieldedMemoAddress
            self.unsignedTx = unsignedTx
            self.isMalformed = isMalformed
        }
    }

    struct TrackResponse {
        public let status: String
        // Absent on the v3 pre-observation body (`signed` / `not_started`, `legs: []`)
        public let fromAsset: String?
        public let toAsset: String?
        public let toAmount: Decimal?
        public let legs: [Leg]
        public let provider: String?
        public let pauseReason: String?
        // The inbound tx hash the server holds (reported through `signed`), when any
        public let hash: String?
        // /v3/split/track only: one entry per output observed on this poll, derived from the payout
        // legs tagged `meta.outputIndex`, sorted by index; `[]` before any output is observable. nil for
        // a single swap.
        public let outputs: [Output]?

        public init(
            status: String,
            fromAsset: String?,
            toAsset: String?,
            toAmount: Decimal?,
            legs: [Leg],
            provider: String?,
            pauseReason: String?,
            hash: String? = nil,
            outputs: [Output]? = nil
        ) {
            self.status = status
            self.fromAsset = fromAsset
            self.toAsset = toAsset
            self.toAmount = toAmount
            self.legs = legs
            self.provider = provider
            self.pauseReason = pauseReason
            self.hash = hash
            self.outputs = outputs
        }

        public struct Output {
            public let index: Int
            public let status: String
            public let toAddress: String?
            public let fromAmount: Decimal?
            public let toAmount: Decimal?
            public let legs: [Leg]

            public init(index: Int, status: String, toAddress: String?, fromAmount: Decimal?, toAmount: Decimal?, legs: [Leg]) {
                self.index = index
                self.status = status
                self.toAddress = toAddress
                self.fromAmount = fromAmount
                self.toAmount = toAmount
                self.legs = legs
            }
        }

        public struct Leg {
            public let status: String
            public let type: String
            public let chainId: String
            public let txHash: String
            public let fromAsset: String
            public let toAsset: String
            public let toAddress: String?
            public let toAmount: Decimal?
            /// /v3/split/track only: the output this leg belongs to (`meta.outputIndex`); nil for the deposit leg
            public let outputIndex: Int?
            /// /v3/split/track only: a refund leg for its output (`meta.refund`)
            public let refund: Bool

            public init(
                status: String,
                type: String,
                chainId: String,
                txHash: String,
                fromAsset: String,
                toAsset: String,
                toAddress: String? = nil,
                toAmount: Decimal? = nil,
                outputIndex: Int? = nil,
                refund: Bool = false
            ) {
                self.status = status
                self.type = type
                self.chainId = chainId
                self.txHash = txHash
                self.fromAsset = fromAsset
                self.toAsset = toAsset
                self.toAddress = toAddress
                self.toAmount = toAmount
                self.outputIndex = outputIndex
                self.refund = refund
            }
        }
    }
}

extension USwapMultiSwapApi {
    /// One `GET /v3/tokens/all` row. `address` is null on a native coin; `providers` may be absent.
    struct CatalogTokenResponse: ImmutableMappable {
        let token: CatalogToken

        init(map: Map) throws {
            token = try CatalogToken(
                identifier: map.value("identifier"),
                address: try? map.value("address"),
                chain: map.value("chain"),
                chainId: map.value("chainId"),
                coingeckoId: try? map.value("coingeckoId"),
                decimals: (try? map.value("decimals")) ?? 0,
                logoURI: try? map.value("logoURI"),
                name: (try? map.value("name")) ?? "",
                shortCode: try? map.value("shortCode"),
                ticker: (try? map.value("ticker")) ?? "",
                providerIds: (try? map.value("providers")) ?? []
            )
        }
    }

    struct ZcashAddressRulesResponse: ImmutableMappable {
        let rules: ZcashAddressRules

        init(map: Map) throws {
            rules = ZcashAddressRules(
                destination: Self.rule(map, key: "destination"),
                refund: Self.rule(map, key: "refund"),
                source: Self.rule(map, key: "source")
            )
        }

        private static func rule(_ map: Map, key: String) -> ZcashAddressRules.Rule? {
            guard let json = map.JSON[key] as? [String: Any] else {
                return nil
            }

            let unified = (json["unified"] as? [String: Any]).map { unified in
                ZcashAddressRules.Unified(
                    receivers: (unified["receivers"] as? [String]) ?? [],
                    requiresOneOf: (unified["requiresOneOf"] as? [String]) ?? []
                )
            }

            return ZcashAddressRules.Rule(
                unified: unified,
                transparent: (json["transparent"] as? Bool) ?? true,
                tex: (json["tex"] as? Bool) ?? false,
                sameAsRefund: (json["sameAsRefund"] as? Bool) ?? false
            )
        }
    }

    struct CheckAddressesResponse: ImmutableMappable {
        let passedAmlCheck: Bool?

        init(map: Map) throws {
            passedAmlCheck = try? map.value("passedAmlCheck")
        }
    }

    struct RateResponse: ImmutableMappable {
        let routes: [RateQuoteResponse]
        let providerErrors: [ProviderErrorResponse]

        init(map: Map) throws {
            // A full refusal may omit routes (or send null) and carry only providerErrors; malformed routes still fail
            routes = map.JSON["routes"] == nil || map.JSON["routes"] is NSNull ? [] : try map.value("routes")
            providerErrors = (try? map.value("providerErrors")) ?? []
        }
    }

    struct ProviderErrorResponse: ImmutableMappable {
        let providerId: String
        let message: String?
        let errorCode: String?
        let minimumAmount: Decimal?
        let maximumAmount: Decimal?

        init(map: Map) throws {
            providerId = ((try? map.value("provider")) ?? (try? map.value("providerId"))) ?? ""
            // The documented key is "error" on both surfaces (API.txt §3 line 187, §4 line 358);
            // "message" is accepted first because it is what some providers actually send.
            message = (try? map.value("message")) ?? (try? map.value("error"))
            errorCode = try? map.value("errorCode")
            minimumAmount = try? map.value("minimumAmount", using: USwapMultiSwapApi.decimalTransform)
            maximumAmount = try? map.value("maximumAmount", using: USwapMultiSwapApi.decimalTransform)
        }

        var providerError: ProviderError {
            ProviderError(
                providerId: providerId,
                message: message,
                errorCode: errorCode,
                minimumAmount: minimumAmount,
                maximumAmount: maximumAmount
            )
        }
    }

    struct RateQuoteResponse: ImmutableMappable {
        let expectedBuyAmount: Decimal
        let minBuyAmount: Decimal?
        let buyAsset: String?
        let estimatedTime: TimeInterval?
        let execution: ExecutionResponse?
        let approvalSpender: String?
        let providerId: String
        let sellAmount: Decimal?
        let minSellAmount: Decimal?
        let exactOutput: Bool
        let addressRules: ZcashAddressRulesResponse?
        let amlPolicy: String?
        let amlProviderId: String?
        let rateId: String?

        init(map: Map) throws {
            expectedBuyAmount = try map.value("expectedBuyAmount", using: USwapMultiSwapApi.decimalTransform)
            minBuyAmount = try? map.value("minBuyAmount", using: USwapMultiSwapApi.decimalTransform)
            buyAsset = try? map.value("buyAsset")
            estimatedTime = try? map.value("estimatedTime.total")
            execution = try? map.value("execution")
            approvalSpender = (try? map.value("approvalSpender")) ?? execution?.approvalSpender
            providerId = ((try? map.value("providers") as [String]) ?? []).first ?? ""
            sellAmount = try? map.value("sellAmount", using: USwapMultiSwapApi.decimalTransform)
            minSellAmount = try? map.value("meta.near.minSellAmount", using: USwapMultiSwapApi.decimalTransform)
            exactOutput = (try? map.value("meta.near.exactOutput")) ?? false
            addressRules = try? map.value("addressRules")
            amlPolicy = try? map.value("amlPolicy")
            amlProviderId = try? map.value("amlProviderId")
            rateId = try? map.value("rate.id")
        }

        var quote: RateQuote {
            RateQuote(
                expectedBuyAmount: expectedBuyAmount,
                minBuyAmount: minBuyAmount,
                buyAsset: buyAsset,
                estimatedTime: estimatedTime,
                approvalSpender: approvalSpender,
                providerId: providerId,
                sellAmount: sellAmount,
                minSellAmount: minSellAmount,
                exactOutput: exactOutput,
                addressRules: addressRules?.rules,
                amlPolicy: amlPolicy,
                amlProviderId: amlProviderId,
                rateId: rateId
            )
        }
    }

    struct SwapResponseMapping: ImmutableMappable {
        let expectedBuyAmount: Decimal
        let minBuyAmount: Decimal?
        let buyAsset: String?
        let estimatedTime: TimeInterval?
        let execution: ExecutionResponse?
        let uuid: String?
        let approvalSpender: String?
        let sellAmount: Decimal?
        let minSellAmount: Decimal?
        let exactOutput: Bool
        let previewToken: String?
        let stubDepositAddress: String?
        let expiresAt: Date?
        let addressRules: ZcashAddressRulesResponse?
        let amlProviderId: String?

        init(map: Map) throws {
            expectedBuyAmount = try map.value("expectedBuyAmount", using: USwapMultiSwapApi.decimalTransform)
            minBuyAmount = try? map.value("minBuyAmount", using: USwapMultiSwapApi.decimalTransform)
            buyAsset = try? map.value("buyAsset")
            estimatedTime = try? map.value("estimatedTime.total")
            // A present execution is parsed strictly, as commit does: a malformed one must fail the
            // preview rather than read as "no execution" and pass for a transfer awaiting its address.
            execution = map.JSON["execution"] == nil || map.JSON["execution"] is NSNull ? nil : try map.value("execution")
            uuid = try? map.value("uuid")
            approvalSpender = (try? map.value("approvalSpender")) ?? execution?.approvalSpender
            sellAmount = try? map.value("sellAmount", using: USwapMultiSwapApi.decimalTransform)
            minSellAmount = try? map.value("meta.near.minSellAmount", using: USwapMultiSwapApi.decimalTransform)
            exactOutput = (try? map.value("meta.near.exactOutput")) ?? false
            previewToken = try? map.value("previewToken")
            stubDepositAddress = try? map.value("stubDepositAddress")
            expiresAt = try? map.value("expiresAt", using: USwapMultiSwapApi.millisecondsDateTransform)
            addressRules = try? map.value("addressRules")
            amlProviderId = try? map.value("amlProviderId")
        }

        var response: SwapResponse {
            SwapResponse(
                expectedBuyAmount: expectedBuyAmount,
                minBuyAmount: minBuyAmount,
                buyAsset: buyAsset,
                estimatedTime: estimatedTime,
                execution: execution?.execution,
                uuid: uuid,
                approvalSpender: approvalSpender,
                sellAmount: sellAmount,
                minSellAmount: minSellAmount,
                exactOutput: exactOutput,
                previewToken: previewToken,
                stubDepositAddress: stubDepositAddress,
                expiresAt: expiresAt,
                addressRules: addressRules?.rules,
                amlProviderId: amlProviderId
            )
        }
    }

    struct CommitResponseMapping: ImmutableMappable {
        let status: String
        let uuid: String?
        let sellAmount: Decimal?
        let expectedBuyAmount: Decimal?
        let minBuyAmount: Decimal?
        let expiresAt: Date?
        let replayed: Bool
        let execution: ExecutionResponse?

        init(map: Map) throws {
            status = try map.value("status")
            uuid = try? map.value("uuid")
            sellAmount = try? map.value("sellAmount", using: USwapMultiSwapApi.decimalTransform)
            expectedBuyAmount = try? map.value("expectedBuyAmount", using: USwapMultiSwapApi.decimalTransform)
            minBuyAmount = try? map.value("minBuyAmount", using: USwapMultiSwapApi.decimalTransform)
            expiresAt = try? map.value("expiresAt", using: USwapMultiSwapApi.millisecondsDateTransform)
            replayed = (try? map.value("replayed")) ?? false
            // Absent means "execute as previewed"; present must parse — a malformed execution that
            // silently became nil would send the preview's stub build.
            if map["execution"].currentValue != nil {
                let parsed: ExecutionResponse = try map.value("execution")
                execution = parsed
            } else {
                execution = nil
            }
        }

        var response: CommitResponse {
            CommitResponse(
                status: status,
                uuid: uuid,
                sellAmount: sellAmount,
                expectedBuyAmount: expectedBuyAmount,
                minBuyAmount: minBuyAmount,
                expiresAt: expiresAt,
                replayed: replayed,
                execution: execution?.execution
            )
        }
    }

    struct SignedResponseMapping: ImmutableMappable {
        let uuid: String
        let status: String
        let hash: String?

        init(map: Map) throws {
            uuid = try map.value("uuid")
            status = try map.value("status")
            hash = try? map.value("hash")
        }

        var response: SignedResponse {
            SignedResponse(uuid: uuid, status: status, hash: hash)
        }
    }

    struct TrackResponseMapping: ImmutableMappable {
        let status: String
        let fromAsset: String?
        let toAsset: String?
        let toAmount: Decimal?
        let legs: [LegMapping]
        let provider: String?
        let pauseReason: String?
        let hash: String?
        /// /v3/split/track answers the /v3/track body with `splitUuid` standing in for `uuid`
        let isSplit: Bool

        init(map: Map) throws {
            // Before the deposit is observed the track body is `{ uuid | splitUuid, status, providers, hash?, legs: [] }`
            // with no assets, so only `status` is required. A split sends `""` for the buy side
            // (`toAsset`, `toAmount`) while its outputs differ or are incomplete, read as nil here.
            status = try map.value("status")
            fromAsset = Self.nonEmpty(try? map.value("fromAsset"))
            toAsset = Self.nonEmpty(try? map.value("toAsset"))
            toAmount = try? map.value("toAmount", using: USwapMultiSwapApi.decimalTransform)
            legs = (try? map.value("legs")) ?? []
            provider = (try? map.value("providers") as [String])?.first
            pauseReason = try? map.value("meta.pauseReason")
            hash = Self.nonEmpty(try? map.value("hash"))
            isSplit = map.JSON["splitUuid"] != nil
        }

        var response: TrackResponse {
            let legs = legs.map(\.leg)
            let outputs = isSplit ? Self.outputs(fromLegs: legs) : nil

            return TrackResponse(
                status: status,
                fromAsset: fromAsset,
                toAsset: toAsset,
                toAmount: toAmount,
                legs: legs,
                provider: provider,
                pauseReason: pauseReason,
                hash: hash,
                outputs: outputs
            )
        }

        /// Groups a split's legs into outputs by `meta.outputIndex` (never by address: several outputs may
        /// share one), sorted by index. The deposit leg carries no index and belongs to no output. An
        /// output's status is its payout leg's; refund legs stay in the output's legs without driving it.
        /// Its `toAmount` is taken only from a completed payout: before that the provider reports its quote there.
        static func outputs(fromLegs legs: [TrackResponse.Leg]) -> [TrackResponse.Output] {
            var groups = [Int: [TrackResponse.Leg]]()
            for leg in legs {
                if let index = leg.outputIndex {
                    groups[index, default: []].append(leg)
                }
            }

            return groups.keys.sorted().map { index in
                let group = groups[index] ?? []
                let payoutLeg = payoutLeg(legs: group)

                return TrackResponse.Output(
                    index: index,
                    status: payoutLeg?.status ?? Swap.Status.notStarted.rawValue,
                    toAddress: payoutLeg?.toAddress,
                    fromAmount: nil,
                    toAmount: payoutLeg?.status == Swap.Status.completed.rawValue ? payoutLeg?.toAmount : nil,
                    legs: group
                )
            }
        }

        /// The leg that decides an output's status. Several non-refund legs for one output are not
        /// expected; when they occur the least favourable one wins (the later one on a tie), so a failed
        /// or still pending payout is never hidden behind a completed one.
        private static func payoutLeg(legs: [TrackResponse.Leg]) -> TrackResponse.Leg? {
            legs.filter { !$0.refund }.reduce(nil as TrackResponse.Leg?) { worst, leg in
                guard let worst else { return leg }
                return severity(status: leg.status) >= severity(status: worst.status) ? leg : worst
            }
        }

        private static func severity(status: String) -> Int {
            switch Swap.Status(rawValue: status) {
            case .completed: 0
            case .failed, .expired, .refunded, .actionRequired: 2
            default: 1
            }
        }

        private static func nonEmpty(_ value: String?) -> String? {
            guard let value, !value.isEmpty else {
                return nil
            }

            return value
        }

        struct LegMapping: ImmutableMappable {
            let status: String
            let type: String
            let chainId: String
            let txHash: String
            let fromAsset: String
            let toAsset: String
            let toAddress: String?
            let toAmount: Decimal?
            let outputIndex: Int?
            let refund: Bool

            init(map: Map) throws {
                status = try map.value("status")
                type = try map.value("type")
                chainId = try map.value("chainId")
                txHash = (try? map.value("hash")) ?? ""
                fromAsset = try map.value("fromAsset")
                toAsset = try map.value("toAsset")
                toAddress = TrackResponseMapping.nonEmpty(try? map.value("toAddress"))
                // A zero amount is a payout not made yet, not a payout of nothing
                let toAmount: Decimal? = try? map.value("toAmount", using: USwapMultiSwapApi.decimalTransform)
                self.toAmount = toAmount.flatMap { $0 > 0 ? $0 : nil }
                outputIndex = try? map.value("meta.outputIndex")
                refund = (try? map.value("meta.refund")) ?? false
            }

            var leg: TrackResponse.Leg {
                TrackResponse.Leg(
                    status: status,
                    type: type,
                    chainId: chainId,
                    txHash: txHash,
                    fromAsset: fromAsset,
                    toAsset: toAsset,
                    toAddress: toAddress,
                    toAmount: toAmount,
                    outputIndex: outputIndex,
                    refund: refund
                )
            }
        }
    }

    enum ExecutionResponse: ImmutableMappable {
        case signedTransaction(chain: String, transactions: [SignableTxResponse], approval: ApprovalResponse?)
        case transfer(chain: String, depositAddress: String, amount: Decimal?, attachment: Attachment?, unsignedTx: SignableTxResponse?)
        case thorchainDeposit(chain: String, inboundAddress: String, memo: String, delivery: DeliveryResponse)
        /// A method this app cannot execute. Parsed, not thrown: a thrown execution would read as "no
        /// execution" and the route would be mistaken for a transfer awaiting its deposit address.
        case unsupported(method: String, chain: String?)

        init(map: Map) throws {
            let method: String = try map.value("method")
            switch method {
            case Execution.signedTransactionMethod:
                self = try .signedTransaction(
                    chain: map.value("chain"),
                    transactions: (try? map.value("transactions")) ?? [],
                    approval: try? map.value("approval")
                )
            case Execution.transferMethod:
                self = try .transfer(
                    chain: map.value("chain"),
                    depositAddress: map.value("depositAddress"),
                    amount: try? map.value("amount", using: USwapMultiSwapApi.decimalTransform),
                    attachment: Attachment(json: map.JSON["attachment"]),
                    unsignedTx: try? map.value("unsignedTx")
                )
            case Execution.thorchainDepositMethod:
                self = try .thorchainDeposit(
                    chain: map.value("chain"),
                    // absent for a settlement-native sell (`delivery.kind == "cosmos_memo"`)
                    inboundAddress: (try? map.value("inboundAddress")) ?? "",
                    memo: map.value("memo"),
                    delivery: map.value("delivery")
                )
            default:
                self = .unsupported(method: method, chain: try? map.value("chain"))
            }
        }

        var approvalSpender: String? {
            switch self {
            case let .signedTransaction(_, _, approval):
                approval?.spender
            case .transfer, .unsupported:
                nil
            case let .thorchainDeposit(_, _, _, delivery):
                delivery.approval?.spender
            }
        }

        var execution: Execution {
            switch self {
            case let .signedTransaction(chain, transactions, approval):
                .signedTransaction(
                    chain: chain,
                    transactions: transactions.map(\.signableTx),
                    approval: approval?.approval
                )
            case let .transfer(chain, depositAddress, amount, attachment, unsignedTx):
                .transfer(
                    chain: chain,
                    depositAddress: depositAddress,
                    amount: amount,
                    attachment: attachment,
                    unsignedTx: unsignedTx?.signableTx
                )
            case let .thorchainDeposit(chain, inboundAddress, memo, delivery):
                .thorchainDeposit(
                    chain: chain,
                    inboundAddress: inboundAddress,
                    memo: memo,
                    delivery: delivery.delivery
                )
            case let .unsupported(method, chain):
                .unsupported(method: method, chain: chain)
            }
        }
    }

    struct SignableTxResponse: ImmutableMappable {
        let kind: String
        let json: [String: Any]
        let innerTx: Any?
        let message: String?
        let psbt: String?
        let xdr: String?

        init(map: Map) throws {
            kind = try map.value("kind")
            json = (try? map.value("json")) ?? map.JSON
            innerTx = try? map.value("tx")
            message = try? map.value("message")
            psbt = try? map.value("psbt")
            xdr = try? map.value("xdr")
        }

        var signableTx: SignableTx {
            SignableTx(
                kind: kind,
                json: json,
                innerTx: innerTx,
                message: message,
                psbt: psbt,
                xdr: xdr
            )
        }
    }

    struct ApprovalResponse: ImmutableMappable {
        let spender: String

        init(map: Map) throws {
            spender = try map.value("spender")
        }

        var approval: Approval {
            Approval(spender: spender)
        }
    }

    struct DeliveryResponse: ImmutableMappable {
        let kind: String
        let router: String?
        let approval: ApprovalResponse?
        let shieldedMemoAddress: String?
        let unsignedTx: SignableTxResponse?
        let isMalformed: Bool

        init(map: Map) throws {
            kind = try map.value("kind")
            router = try? map.value("router")
            approval = try? map.value("approval")
            shieldedMemoAddress = try? map.value("shieldedMemoAddress")
            unsignedTx = try? map.value("unsignedTx")
            isMalformed = ["router", "shieldedMemoAddress"].contains { key in
                guard let value = map.JSON[key], !(value is NSNull) else {
                    return false
                }
                return !(value is String)
            }
        }

        var delivery: Delivery {
            Delivery(
                kind: kind,
                router: router,
                approval: approval?.approval,
                shieldedMemoAddress: shieldedMemoAddress,
                unsignedTx: unsignedTx?.signableTx,
                isMalformed: isMalformed
            )
        }
    }
}
