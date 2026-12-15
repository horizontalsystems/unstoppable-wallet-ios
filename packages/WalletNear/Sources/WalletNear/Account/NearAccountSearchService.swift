import BigInt
import Foundation
import NearKit
import WalletCore

/// A NEAR account the phrase's key may control, with the details the account picker shows and orders by.
/// Unchecked: every stored property is an immutable value, but the pinned BigInt does not declare `BigUInt` Sendable.
public struct NearAccountCandidate: @unchecked Sendable {
    public let accountId: String
    public let isImplicit: Bool
    /// The available balance in yocto: the sort key.
    let available: BigUInt?
    public let hasContract: Bool?
    /// The account exists but the phrase's key is not among its full-access keys; nil when unknown.
    public let accessLost: Bool?
    /// A key other than the phrase's can also sign anything for the account; nil when unknown.
    public let otherFullAccessKeys: Bool?

    /// The available balance in NEAR; nil when unknown.
    public var availableNear: Decimal? {
        available.map { NearAmount.toNear(yocto: $0) }
    }
}

/// What the chain says about an account name the user typed.
public enum NearAccountNameCheck: Sendable {
    case valid
    case notFound
    case noAccess
    case checkFailed
}

/// Every NEAR kit call the account picker and the account name screens make, for the public key of a restored phrase.
/// Keeps the public key only, never the seed or the account type (`docs/CRYPTO_GUIDELINES.md` §1).
/// Unchecked: all stored properties are immutable lets of value types, so it is safe to use from any thread.
public final class NearAccountSearchService: @unchecked Sendable {
    private let publicKey: NearKit.PublicKey
    private let network: NearKit.Network
    private let rpcUrls: [URL]
    private let fastNearApiKey: String?

    init(publicKey: NearKit.PublicKey, network: NearKit.Network, rpcUrls: [URL], fastNearApiKey: String?) {
        self.publicKey = publicKey
        self.network = network
        self.rpcUrls = rpcUrls
        self.fastNearApiKey = fastNearApiKey
    }

    /// The account the phrase opens by default.
    public var implicitAccountId: String {
        publicKey.implicitAccountId
    }

    /// Whether the text is a well-formed NEAR account id; no network call.
    public static func isValid(accountId: String) -> Bool {
        NearKit.Kit.isValid(accountId: accountId)
    }

    /// The phrase's accounts with their details, in the search's order: the implicit account first, then the index's
    /// order. The implicit account is always listed, even unfunded. Errors, cancellation included, are thrown as is.
    public func find() async throws -> [NearAccountCandidate] {
        let accountIds = try await NearKit.Kit.findAccounts(publicKey: publicKey, network: network, rpcUrls: rpcUrls, fastNearApiKey: fastNearApiKey)

        let found = await withTaskGroup(of: NearAccountCandidate.self) { group in
            for accountId in accountIds {
                group.addTask { await self.candidate(accountId: accountId) }
            }

            var result = [NearAccountCandidate]()
            for await account in group {
                result.append(account)
            }
            return result
        }

        // a cancel during the details phase throws, as the search itself would
        try Task.checkCancellation()

        let byId = Dictionary(found.map { ($0.accountId, $0) }, uniquingKeysWith: { first, _ in first })
        return accountIds.compactMap { byId[$0] }
    }

    /// Details only inform the choice: an account whose details fail to load is still returned, with unknown details.
    /// A malformed id is returned with unknown details and no network call.
    public func candidate(accountId: String) async -> NearAccountCandidate {
        guard Self.isValid(accountId: accountId) else {
            return NearAccountCandidate(accountId: accountId, isImplicit: false, available: nil, hasContract: nil, accessLost: nil, otherFullAccessKeys: nil)
        }

        async let state = try? NearKit.Kit.accountState(accountId: accountId, network: network, rpcUrls: rpcUrls, fastNearApiKey: fastNearApiKey)
        async let keys = try? NearKit.Kit.accessKeys(accountId: accountId, network: network, rpcUrls: rpcUrls, fastNearApiKey: fastNearApiKey)

        let accountState = await state
        let fullAccessKeys = await keys?.filter(\.isFullAccess).map(\.publicKey)
        let ownKey = publicKey.description

        return NearAccountCandidate(
            accountId: accountId,
            isImplicit: accountId == implicitAccountId,
            available: accountState?.available,
            hasContract: accountState?.hasContract,
            accessLost: accountState.flatMap { state in fullAccessKeys.map { state.exists && !$0.contains(ownKey) } },
            otherFullAccessKeys: fullAccessKeys.map { $0.contains { $0 != ownKey } }
        )
    }

    /// The account must exist and the phrase's key must have full access to it. A malformed id is `.notFound` without a
    /// network call: no account can have it, and the answer is final (`.checkFailed` would invite a retry). Callers
    /// still check the format first with `isValid(accountId:)` to show their own message.
    public func check(accountId: String) async -> NearAccountNameCheck {
        guard Self.isValid(accountId: accountId) else {
            return .notFound
        }

        do {
            let accountState = try await NearKit.Kit.accountState(accountId: accountId, network: network, rpcUrls: rpcUrls, fastNearApiKey: fastNearApiKey)
            if !accountState.exists {
                return .notFound
            } else if try await !NearKit.Kit.hasFullAccess(accountId: accountId, publicKey: publicKey, network: network, rpcUrls: rpcUrls, fastNearApiKey: fastNearApiKey) {
                return .noAccess
            } else {
                return .valid
            }
        } catch {
            return .checkFailed
        }
    }

    /// True only when the implicit account is known to exist and the phrase's key is known to be gone from it. A check
    /// that fails returns false: a failed search is usually the connection, and the implicit account is the phrase's own.
    public func defaultAccountAccessLost() async -> Bool {
        guard let accountState = try? await NearKit.Kit.accountState(accountId: implicitAccountId, network: network, rpcUrls: rpcUrls, fastNearApiKey: fastNearApiKey),
              accountState.exists,
              let hasFullAccess = try? await NearKit.Kit.hasFullAccess(accountId: implicitAccountId, publicKey: publicKey, network: network, rpcUrls: rpcUrls, fastNearApiKey: fastNearApiKey)
        else {
            return false
        }

        return !hasFullAccess
    }
}

public extension NearPlugin {
    /// The account search of a restored phrase; nil unless `accountType` is `.mnemonic`, the network is mainnet and the
    /// key derives. Testnet and watch accounts always open the implicit account or the watched address. The account
    /// type is checked before the kit manager, so a call with no account returns nil on an unbootstrapped plugin.
    func accountSearchService(accountType: AccountType?) -> NearAccountSearchService? {
        guard case .mnemonic = accountType else {
            return nil
        }

        let network = kitManager.network

        guard network == .mainNet, let seed = accountType?.mnemonicSeed, let publicKey = try? NearKit.Signer.publicKey(seed: seed) else {
            return nil
        }

        return NearAccountSearchService(
            publicKey: publicKey,
            network: network,
            rpcUrls: nodeManager.rpcUrls(network: network),
            fastNearApiKey: fastNearApiKey
        )
    }
}
