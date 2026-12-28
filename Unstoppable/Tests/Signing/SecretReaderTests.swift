import Foundation
import HdWalletKit
import os
import Testing
@testable import WalletCore

/// A background read of a source that needs the user waits for the next read the user starts.
struct SecretReaderTests {
    private let account = SigningFixture.account(type: .mnemonic(words: SigningFixture.words, salt: "", bip39Compliant: true))

    @Test func backgroundReadIsServedByTheNextUserRead() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true)
        let store = PendingSecretRequestStore()
        let (publicKeyManager, _) = try SigningFixture.publicKeyManager()
        let provider = SignerProvider(secretReader: SecretReader(source: source, pendingRequestStore: store, isBlocked: { false }), publicKeyManager: publicKeyManager)
        let signer = try #require(provider.signer(for: account))

        let context = SigningContext(accountId: account.id, blockchainUid: nil, purpose: .transaction)
        let key = KeyRef.derived(curve: .secp256k1, path: CoreKeyRefs.bitcoinAccountPath(purpose: .bip84, coinType: 0, account: 10))
        let request = PublicKeyRequest(key: key, kind: .extendedPublicKey)

        // a retry of the same read waits once
        for _ in 0 ..< 2 {
            await #expect(throws: AccountSignerError.interactionRequired) {
                try await signer.publicKeys(for: [request], context: context, initiation: .background)
            }
        }
        #expect(source.readCount == 0)
        #expect(store.pending(for: account.id).map(\.purpose) == [.publicKeys([request])])
        #expect(publicKeyManager.extendedPublicKey(account: account, key: key) == nil)

        let signing = SigningRequest(key: CoreKeyRefs.tron, scheme: .ecdsaRecoverable, payload: Data(repeating: 1, count: 32))
        #expect(try await signer.sign([signing], context: context).count == 1)
        #expect(source.readCount == 1)
        #expect(store.pending(for: account.id).isEmpty)
        #expect(publicKeyManager.extendedPublicKey(account: account, key: key) != nil)
    }

    @Test func blockedReaderReadsNothing() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)))
        let reader = SecretReader(source: source, pendingRequestStore: PendingSecretRequestStore(), isBlocked: { true })

        await #expect(throws: AccountSignerError.secretUnavailable) {
            try await reader.withSecret(accountId: account.id, purpose: .export(.backup), initiation: .user) { _ in }
        }
        #expect(source.readCount == 0)
    }

    /// A served request that fails waits again, but not in place of a newer one.
    @Test func failedRequestIsRestored() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true)
        let store = PendingSecretRequestStore()
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { false })
        let accountId = account.id
        let newer = PendingSecretRequest(purpose: .export(.backup)) { _ in }

        store.park(PendingSecretRequest(purpose: .publicKeys([])) { _ in throw AccountSignerError.invalidSecret }, for: accountId)
        store.park(PendingSecretRequest(purpose: .export(.backup)) { _ in
            store.park(newer, for: accountId)
            throw AccountSignerError.invalidSecret
        }, for: accountId)

        try await reader.withSecret(accountId: accountId, purpose: .export(.revealToUser), initiation: .user) { _ in }
        #expect(Set(store.pending(for: accountId).map(\.purpose)) == [.publicKeys([]), .export(.backup)])
        #expect(store.pending(for: accountId).count == 2)

        // the newer one serves without an error, so only the other is left
        try await reader.withSecret(accountId: accountId, purpose: .export(.revealToUser), initiation: .user) { _ in }
        #expect(store.pending(for: accountId).map(\.purpose) == [.publicKeys([])])

        store.remove(accountId: accountId)
        #expect(store.pending(for: accountId).isEmpty)
    }

    @Test func parkedRequestIsServedWhenTheUserReadFails() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true)
        let store = PendingSecretRequestStore()
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { false })
        let servedCount = OSAllocatedUnfairLock(initialState: 0)

        store.park(PendingSecretRequest(purpose: .publicKeys([])) { _ in servedCount.withLock { $0 += 1 } }, for: account.id)

        await #expect(throws: BodyError.failed) {
            try await reader.withSecret(accountId: account.id, purpose: .export(.revealToUser), initiation: .user) { _ in throw BodyError.failed }
        }
        #expect(servedCount.withLock { $0 } == 1)
        #expect(store.pending(for: account.id).isEmpty)
    }

    /// A request that fails after its account was removed has nothing to wait for.
    @Test func failedRequestOfARemovedAccountIsNotRestored() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true)
        let store = PendingSecretRequestStore()
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { false })
        let accountId = account.id
        let removals: [@Sendable () -> Void] = [{ store.remove(accountId: accountId) }, { store.clear() }]

        for removal in removals {
            store.park(PendingSecretRequest(purpose: .publicKeys([])) { _ in
                removal()
                throw AccountSignerError.invalidSecret
            }, for: accountId)

            try await reader.withSecret(accountId: accountId, purpose: .export(.revealToUser), initiation: .user) { _ in }
            #expect(store.pending(for: accountId).isEmpty)
        }
    }

    /// The newer request was served by another drain while the older one was still being served.
    @Test func obsoleteRequestIsNotRestored() {
        let store = PendingSecretRequestStore()
        let request = PendingSecretRequest(purpose: .publicKeys([])) { _ in }

        store.park(request, for: account.id)
        let older = store.drain(for: account.id)
        store.park(request, for: account.id)
        let newer = store.drain(for: account.id)
        #expect(newer.requests.count == 1)

        store.finish(newer, restoring: [])
        store.finish(older, restoring: older.requests)
        #expect(store.pending(for: account.id).isEmpty)
    }

    /// The wait for the wipe begins after the parked keys are derived and before they are stored.
    @Test func requestWithABlockedStoreWaitsForTheNextRead() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true)
        let store = PendingSecretRequestStore()
        let isStoreBlocked = OSAllocatedUnfairLock(initialState: true)
        let (publicKeyManager, _) = try SigningFixture.publicKeyManager(isBlocked: { isStoreBlocked.withLock { $0 } })
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { false })
        let signer = try #require(SignerProvider(secretReader: reader, publicKeyManager: publicKeyManager).signer(for: account))
        let context = SigningContext(accountId: account.id, blockchainUid: nil, purpose: .transaction)
        let request = PublicKeyRequest(key: CoreKeyRefs.tron, kind: .publicKey)

        await #expect(throws: AccountSignerError.interactionRequired) {
            try await signer.publicKeys(for: [request], context: context, initiation: .background)
        }

        try await reader.withSecret(accountId: account.id, purpose: .export(.revealToUser), initiation: .user) { _ in }
        #expect(store.pending(for: account.id).map(\.purpose) == [.publicKeys([request])])
        #expect(publicKeyManager.publicKey(account: account, key: request.key) == nil)

        isStoreBlocked.withLock { $0 = false }
        try await reader.withSecret(accountId: account.id, purpose: .export(.revealToUser), initiation: .user) { _ in }
        #expect(store.pending(for: account.id).isEmpty)
        #expect(publicKeyManager.publicKey(account: account, key: request.key) != nil)
    }

    /// The wait for the wipe begins while the source prompts the user.
    @Test func readBlockedDuringThePromptUsesNoSecret() async throws {
        let isBlocked = OSAllocatedUnfairLock(initialState: false)
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true) {
            isBlocked.withLock { $0 = true }
        }
        let store = PendingSecretRequestStore()
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { isBlocked.withLock { $0 } })
        let useCount = OSAllocatedUnfairLock(initialState: 0)

        store.park(PendingSecretRequest(purpose: .publicKeys([])) { _ in useCount.withLock { $0 += 1 } }, for: account.id)

        await #expect(throws: AccountSignerError.secretUnavailable) {
            try await reader.withSecret(accountId: account.id, purpose: .export(.revealToUser), initiation: .user) { _ in useCount.withLock { $0 += 1 } }
        }
        #expect(source.readCount == 1)
        #expect(useCount.withLock { $0 } == 0)
        #expect(store.pending(for: account.id).count == 1)
    }

    /// The wait for the wipe begins while the user's own read uses the secret.
    @Test func parkedRequestIsNotServedOnceBlocked() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true)
        let store = PendingSecretRequestStore()
        let isBlocked = OSAllocatedUnfairLock(initialState: false)
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { isBlocked.withLock { $0 } })
        let servedCount = OSAllocatedUnfairLock(initialState: 0)

        store.park(PendingSecretRequest(purpose: .publicKeys([])) { _ in servedCount.withLock { $0 += 1 } }, for: account.id)

        try await reader.withSecret(accountId: account.id, purpose: .export(.revealToUser), initiation: .user) { _ in isBlocked.withLock { $0 = true } }
        #expect(servedCount.withLock { $0 } == 0)
        #expect(store.pending(for: account.id).map(\.purpose) == [.publicKeys([])])
    }

    @Test func removalOfTheAccountStopsTheServing() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true)
        let store = PendingSecretRequestStore()
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { false })
        let accountId = account.id
        let served = OSAllocatedUnfairLock(initialState: [SecretPurpose]())

        store.park(PendingSecretRequest(purpose: .publicKeys([])) { _ in
            served.withLock { $0.append(.publicKeys([])) }
            store.remove(accountId: accountId)
        }, for: accountId)
        store.park(PendingSecretRequest(purpose: .export(.backup)) { _ in served.withLock { $0.append(.export(.backup)) } }, for: accountId)

        try await reader.withSecret(accountId: accountId, purpose: .export(.revealToUser), initiation: .user) { _ in }
        #expect(served.withLock { $0 } == [.publicKeys([])])
        #expect(store.pending(for: accountId).isEmpty)
    }

    /// The task is cancelled while the source prompts the user.
    @Test func readCancelledDuringThePromptUsesNoSecret() async throws {
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), requiresUserInteraction: true) {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        let store = PendingSecretRequestStore()
        let reader = SecretReader(source: source, pendingRequestStore: store, isBlocked: { false })
        let accountId = account.id
        let useCount = OSAllocatedUnfairLock(initialState: 0)

        store.park(PendingSecretRequest(purpose: .publicKeys([])) { _ in useCount.withLock { $0 += 1 } }, for: accountId)

        // a task of its own, so that the test's is not cancelled
        let read = Task {
            try await reader.withSecret(accountId: accountId, purpose: .export(.revealToUser), initiation: .user) { _ in useCount.withLock { $0 += 1 } }
        }
        await #expect(throws: CancellationError.self) {
            try await read.value
        }
        #expect(source.readCount == 1)
        #expect(useCount.withLock { $0 } == 0)
        #expect(store.pending(for: accountId).count == 1)
    }

    private enum BodyError: Error {
        case failed
    }
}
