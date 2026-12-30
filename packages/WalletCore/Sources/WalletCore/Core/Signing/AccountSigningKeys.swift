import Foundation
import HdWalletKit

/// Gives a kit manager the public key an account signs with on its chain, or the extended public key its addresses are derived
/// from. Managers create kits synchronously, and the key may not be stored yet (the backfill of an updated app is still running,
/// or it failed). It is then read from the signer asynchronously: the kit is not created now, and the manager is told when to
/// try again. Safe to call from any thread.
///
/// `@unchecked Sendable`: the only mutable state is behind `lock`.
public final class AccountSigningKeys: @unchecked Sendable {
    /// After a read that failed, no new one starts for this time, counted from its start: each wallet of a chain asks in turn.
    /// Shorter than the delay of the first retry of `AdapterManager`, which starts later than the read and must read again.
    private static let failureCooldown: TimeInterval = 1.5

    private struct RequestId: Hashable {
        let accountId: String
        let request: PublicKeyRequest
    }

    /// Who is told when a read has ended.
    private struct Waiters {
        /// By chain; called only when the key is stored.
        var onStored = [String: @Sendable () -> Void]()
        var continuations = [CheckedContinuation<Void, Never>]()

        mutating func add(_ waiter: Waiter, blockchainUid: String) {
            switch waiter {
            case let .onStored(callback): onStored[blockchainUid] = callback
            case let .continuation(continuation): continuations.append(continuation)
            }
        }
    }

    private enum Waiter {
        case onStored(@Sendable () -> Void)
        case continuation(CheckedContinuation<Void, Never>)
    }

    private let signerProvider: any ISignerProvider
    private let publicKeyManager: AccountPublicKeyManager
    /// For tests: called at the end of each read, after the callbacks, with whether the key is stored. `nil` in the app.
    private let onLoadFinished: (@Sendable (Bool) -> Void)?

    private let lock = NSLock()
    /// The reads that are running, each shared by all who need its key: the EVM chains have one in common.
    private var waiting = [RequestId: Waiters]()
    /// The system uptime at the start of the last read that did not store the key.
    private var lastFailure = [RequestId: TimeInterval]()

    init(signerProvider: any ISignerProvider, publicKeyManager: AccountPublicKeyManager, onLoadFinished: (@Sendable (Bool) -> Void)? = nil) {
        self.signerProvider = signerProvider
        self.publicKeyManager = publicKeyManager
        self.onLoadFinished = onLoadFinished
    }

    /// `key` is the one the chain declares for the public key cache, so that the signer checks each signature against the
    /// stored public key.
    ///
    /// Throws `KeyError.notStored` when the public key is missing or its stored value is not a valid key, which is then
    /// replaced. `onStored` is called once the key is there, on any thread and at most once per chain. It is not called when
    /// the key could not be read or a read has just failed: a later call tries again.
    func signingKey(account: Account, key: KeyRef, blockchainUid: String, onStored: @escaping @Sendable () -> Void) throws -> SigningKey {
        guard let signer = signerProvider.signer(for: account) else {
            throw KeyError.noSigner
        }

        if let publicKey = try publicKeyManager.storedPublicKey(accountId: account.id, key: key), key.isValid(publicKey: publicKey) {
            return SigningKey(signer: signer, key: key, publicKey: publicKey, accountId: account.id, blockchainUid: blockchainUid)
        }

        loadMissing(PublicKeyRequest(key: key, kind: .publicKey), accountId: account.id, signer: signer, blockchainUid: blockchainUid, onStored: onStored)

        throw KeyError.notStored
    }

    /// The account-level key a Bitcoin-family kit derives its addresses from. A missing or invalid one is read, and `onStored`
    /// called, as in `signingKey(account:key:blockchainUid:onStored:)`.
    func extendedPublicKey(account: Account, key: KeyRef, blockchainUid: String, onStored: @escaping @Sendable () -> Void) throws -> HDPublicKey {
        guard let signer = signerProvider.signer(for: account) else {
            throw KeyError.noSigner
        }

        if let publicKey = try publicKeyManager.storedExtendedPublicKey(accountId: account.id, key: key) {
            return publicKey
        }

        loadMissing(PublicKeyRequest(key: key, kind: .extendedPublicKey), accountId: account.id, signer: signer, blockchainUid: blockchainUid, onStored: onStored)

        throw KeyError.notStored
    }

    /// The stored key, else the one a single background read stores: it is parked when the secret source needs the user. `nil`
    /// when the key could not be read, or a read has just failed.
    func loadExtendedPublicKey(account: Account, key: KeyRef, blockchainUid: String) async -> HDPublicKey? {
        let accountId = account.id

        do {
            if let publicKey = try publicKeyManager.storedExtendedPublicKey(accountId: accountId, key: key) {
                return publicKey
            }
        } catch {
            return nil
        }

        guard let signer = signerProvider.signer(for: account) else {
            return nil
        }

        let id = RequestId(accountId: accountId, request: PublicKeyRequest(key: key, kind: .extendedPublicKey))
        await withCheckedContinuation {
            load(id: id, signer: signer, blockchainUid: blockchainUid, initiation: .background, waiter: .continuation($0))
        }

        return try? publicKeyManager.storedExtendedPublicKey(accountId: accountId, key: key)
    }

    /// The read of a key a kit cannot be created without. It is usually not triggered by the user but by `AdapterManager`: at
    /// launch, on a timed retry or in the foreground. The read is still a `.user` one, which is harmless while no secret source
    /// prompts. Before one that does is added, these reads must become `.background`, and `onStored` must also be called when a
    /// parked read is served.
    private func loadMissing(_ request: PublicKeyRequest, accountId: String, signer: any IAccountSigner, blockchainUid: String, onStored: @escaping @Sendable () -> Void) {
        load(id: RequestId(accountId: accountId, request: request), signer: signer, blockchainUid: blockchainUid, initiation: .user, waiter: .onStored(onStored))
    }

    /// Joins the read of the key that is running, or starts one. After a recent failure it does neither: a continuation is
    /// then resumed at once.
    private func load(id: RequestId, signer: any IAccountSigner, blockchainUid: String, initiation: SecretInitiation, waiter: Waiter) {
        let startTime = ProcessInfo.processInfo.systemUptime
        let (isStarted, isRefused) = lock.withLock {
            if waiting[id] != nil {
                waiting[id]?.add(waiter, blockchainUid: blockchainUid)
                return (false, false)
            }

            if let failure = lastFailure[id], startTime - failure < Self.failureCooldown {
                return (false, true)
            }

            var waiters = Waiters()
            waiters.add(waiter, blockchainUid: blockchainUid)
            waiting[id] = waiters
            return (true, false)
        }

        if isRefused, case let .continuation(continuation) = waiter {
            continuation.resume()
        }

        guard isStarted else {
            return
        }

        Task { [self] in
            let context = SigningContext(accountId: id.accountId, blockchainUid: blockchainUid, purpose: .transaction)
            let isStored = await publicKeyManager.load(request: id.request, signer: signer, context: context, initiation: initiation)
            let waiters = lock.withLock {
                lastFailure[id] = isStored ? nil : startTime
                return waiting.removeValue(forKey: id)
            }

            if isStored {
                waiters?.onStored.values.forEach { $0() }
            }

            waiters?.continuations.forEach { $0.resume() }

            onLoadFinished?(isStored)
        }
    }
}

extension AccountSigningKeys {
    enum KeyError: Error {
        case noSigner
        case notStored
        case invalidPublicKey
        case invalidSignatureCount
    }
}

/// A key of an account and the signer that holds it: what the signer adapter of a kit is made of. A chain package gets one
/// from `PluginContext.signingKey(account:key:blockchainType:)`.
public struct SigningKey: Sendable {
    let signer: any IAccountSigner
    let key: KeyRef
    /// 33 bytes compressed for secp256k1, 32 bytes for ed25519.
    public let publicKey: Data
    let accountId: String
    let blockchainUid: String

    /// One payload is one call to the account's signer, which refuses a key that does not match `publicKey`.
    public func sign(_ payload: Data, scheme: SignatureScheme, purpose: SigningContext.Purpose) async throws -> Data {
        let request = SigningRequest(key: key, scheme: scheme, payload: payload, expectedPublicKey: publicKey)
        let context = SigningContext(accountId: accountId, blockchainUid: blockchainUid, purpose: purpose)
        let signatures = try await signer.sign([request], context: context)

        guard signatures.count == 1 else {
            throw AccountSigningKeys.KeyError.invalidSignatureCount
        }

        return signatures[0]
    }
}
