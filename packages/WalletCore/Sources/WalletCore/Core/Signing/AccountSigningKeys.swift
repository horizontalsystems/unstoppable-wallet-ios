import Foundation

/// Gives a kit manager the public key an account signs with on its chain. Managers create kits synchronously, and the key may
/// not be stored yet (the backfill of an updated app is still running, or it failed). It is then read from the signer
/// asynchronously: the kit is not created now, and the manager is told when to try again. Safe to call from any thread.
///
/// `@unchecked Sendable`: the only mutable state is behind `lock`.
public final class AccountSigningKeys: @unchecked Sendable {
    /// After a read that failed, no new one starts for this time, counted from its start: each wallet of a chain asks in turn.
    /// Shorter than the delay of the first retry of `AdapterManager`, which starts later than the read and must read again.
    private static let failureCooldown: TimeInterval = 1.5

    private struct RequestId: Hashable {
        let accountId: String
        let key: KeyRef
    }

    private let signerProvider: any ISignerProvider
    private let publicKeyManager: AccountPublicKeyManager
    /// For tests: called at the end of each read, after the callbacks, with whether the key is stored. `nil` in the app.
    private let onLoadFinished: (@Sendable (Bool) -> Void)?

    private let lock = NSLock()
    /// By request, the callbacks of the chains that wait for it: the EVM chains share one key.
    private var waiting = [RequestId: [String: @Sendable () -> Void]]()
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

        load(id: RequestId(accountId: account.id, key: key), signer: signer, blockchainUid: blockchainUid, onStored: onStored)

        throw KeyError.notStored
    }

    private func load(id: RequestId, signer: any IAccountSigner, blockchainUid: String, onStored: @escaping @Sendable () -> Void) {
        let startTime = ProcessInfo.processInfo.systemUptime
        let isStarted = lock.withLock {
            if waiting[id] != nil {
                waiting[id]?[blockchainUid] = onStored
                return false
            }

            if let failure = lastFailure[id], startTime - failure < Self.failureCooldown {
                return false
            }

            waiting[id] = [blockchainUid: onStored]
            return true
        }

        guard isStarted else {
            return
        }

        Task { [self] in
            let context = SigningContext(accountId: id.accountId, blockchainUid: blockchainUid, purpose: .transaction)
            let isStored = await publicKeyManager.load(key: id.key, signer: signer, context: context)
            let callbacks = lock.withLock {
                lastFailure[id] = isStored ? nil : startTime
                return waiting.removeValue(forKey: id)
            }

            if isStored {
                callbacks?.values.forEach { $0() }
            }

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
