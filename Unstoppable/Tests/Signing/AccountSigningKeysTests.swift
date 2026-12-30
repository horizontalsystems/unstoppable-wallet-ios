import Foundation
import HdWalletKit
import Testing
@testable import WalletCore

struct AccountSigningKeysTests {
    /// The chains that ask while the key is missing share one read, and each is told once. An invalid stored value counts as
    /// missing and is replaced.
    @Test(.timeLimit(.minutes(1)), arguments: [nil, Data(repeating: 0xFF, count: 33)])
    func missingKeyIsReadOnce(storedValue: Data?) async throws {
        let account = SigningFixture.account(type: .mnemonic(words: SigningFixture.words, salt: "", bip39Compliant: true))
        let key = CoreKeyRefs.evm(coinType: 60)
        let (manager, _) = try SigningFixture.publicKeyManager()

        if let storedValue {
            try manager.store(accountId: account.id, requests: [PublicKeyRequest(key: key, kind: .publicKey)], values: [storedValue])
        }

        // holds the read until every chain has asked
        let gate = DispatchSemaphore(value: 0)
        let source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)), onRead: { gate.wait() })
        let reader = SecretReader(source: source, pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        let signingKeys = AccountSigningKeys(signerProvider: SignerProvider(secretReader: reader, publicKeyManager: manager), publicKeyManager: manager)
        let (events, continuation) = AsyncStream.makeStream(of: String.self)

        for uid in ["ethereum", "ethereum", "base"] {
            #expect(throws: AccountSigningKeys.KeyError.notStored) {
                try signingKeys.signingKey(account: account, key: key, blockchainUid: uid) { continuation.yield(uid) }
            }
        }
        gate.signal()

        var notified = [String]()
        for await uid in events {
            notified.append(uid)
            if notified.count == 2 {
                break
            }
        }

        #expect(notified.sorted() == ["base", "ethereum"])
        #expect(source.readCount == 1)

        let stored = try signingKeys.signingKey(account: account, key: key, blockchainUid: "ethereum", onStored: {})
        #expect(stored.publicKey == manager.publicKey(account: account, key: key))
        #expect(stored.publicKey != storedValue)
        #expect(source.readCount == 1)
    }

    /// A signer that returns anything but one valid key stores nothing, and the kit is not told to try again at once.
    @Test(.timeLimit(.minutes(1)), arguments: [[], [Data(repeating: 0xFF, count: 33)]])
    func invalidResultIsNotStored(result: [Data]) async throws {
        let account = SigningFixture.account(type: .mnemonic(words: SigningFixture.words, salt: "", bip39Compliant: true))
        let key = CoreKeyRefs.evm(coinType: 60)
        let (manager, storage) = try SigningFixture.publicKeyManager()
        let signer = StubSigner(publicKeys: result)
        let context = SigningContext(accountId: account.id, blockchainUid: nil, purpose: .transaction)

        #expect(await manager.load(request: PublicKeyRequest(key: key, kind: .publicKey), signer: signer, context: context, initiation: .user) == false)

        let (finishedLoads, loads) = AsyncStream.makeStream(of: Bool.self)
        let signingKeys = AccountSigningKeys(signerProvider: StubSignerProvider(signer: signer), publicKeyManager: manager, onLoadFinished: { loads.yield($0) })
        await confirmation(expectedCount: 0) { stored in
            #expect(throws: AccountSigningKeys.KeyError.notStored) {
                try signingKeys.signingKey(account: account, key: key, blockchainUid: "ethereum") { stored() }
            }

            // the callbacks precede the end of the read
            var iterator = finishedLoads.makeAsyncIterator()
            #expect(await iterator.next() == false)
        }

        #expect(try storage.records(accountId: account.id).isEmpty)
    }

    @Test(.timeLimit(.minutes(1))) func extendedPublicKeyIsLoadedWhenMissing() async throws {
        let env = try ExtendedKeyEnvironment()

        try await env.expectLoad()

        let publicKey = try env.signingKeys.extendedPublicKey(account: env.account, key: env.key, blockchainUid: "bitcoin", onStored: {})
        #expect(publicKey.raw == env.expected.raw)
        #expect(publicKey.chainCode == env.expected.chainCode)
        #expect(env.source.readCount == 1)
    }

    /// Not the public key of an HD account: one of depth 0, and a private key.
    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func invalidExtendedPublicKeyIsReplaced(isPrivate: Bool) async throws {
        let env = try ExtendedKeyEnvironment()
        let invalid = isPrivate ? HDExtendedKey.private(key: env.accountKey) : .public(key: env.masterKey.publicKey())
        try env.manager.store(accountId: env.account.id, requests: [PublicKeyRequest(key: env.key, kind: .extendedPublicKey)], values: [invalid.serialized])

        #expect(env.manager.extendedPublicKey(account: env.account, key: env.key) == nil)
        try await env.expectLoad()
        #expect(env.manager.extendedPublicKey(account: env.account, key: env.key)?.raw == env.expected.raw)
    }

    /// Those who ask while the key is being read share the read.
    @Test(.timeLimit(.minutes(1))) func backgroundLoadStoresTheKey() async throws {
        let env = try ExtendedKeyEnvironment()

        async let first = env.signingKeys.loadExtendedPublicKey(account: env.account, key: env.key, blockchainUid: "bitcoin")
        async let second = env.signingKeys.loadExtendedPublicKey(account: env.account, key: env.key, blockchainUid: "bitcoin")
        let loaded = await [first, second]

        #expect(loaded.map { $0?.raw } == [env.expected.raw, env.expected.raw])
        #expect(try env.manager.storedExtendedPublicKey(accountId: env.account.id, key: env.key)?.raw == env.expected.raw)

        let readCount = env.source.readCount
        #expect(await env.signingKeys.loadExtendedPublicKey(account: env.account, key: env.key, blockchainUid: "bitcoin") != nil)
        #expect(env.source.readCount == readCount)
    }
}

/// A mnemonic account without stored keys, and one of its Bitcoin account keys above the ones stored up front.
private struct ExtendedKeyEnvironment {
    let account = SigningFixture.account(type: .mnemonic(words: SigningFixture.words, salt: "", bip39Compliant: true))
    let key: KeyRef
    let masterKey: HDPrivateKey
    let accountKey: HDPrivateKey
    let manager: AccountPublicKeyManager
    let source: InMemorySecretSource
    let signingKeys: AccountSigningKeys

    var expected: HDPublicKey {
        accountKey.publicKey()
    }

    init() throws {
        let wallet = try HDWallet(seed: #require(account.type.mnemonicSeed), coinType: 0, xPrivKey: HDExtendedKeyVersion.xprv.rawValue, purpose: .bip84)
        masterKey = wallet.masterKey
        accountKey = try wallet.privateKey(account: 10)
        key = try #require(CoreKeyRefs.bitcoinAccountKey(accountType: account.type, purpose: .bip84, coinType: 0, account: 10))
        manager = try SigningFixture.publicKeyManager().0
        source = try InMemorySecretSource(secret: #require(AccountSecret(accountType: account.type)))
        let reader = SecretReader(source: source, pendingRequestStore: PendingSecretRequestStore(), isBlocked: { false })
        signingKeys = AccountSigningKeys(signerProvider: SignerProvider(secretReader: reader, publicKeyManager: manager), publicKeyManager: manager)
    }

    /// The key is missing now, is read once and is then announced once.
    func expectLoad() async throws {
        await confirmation { stored in
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)

            #expect(throws: AccountSigningKeys.KeyError.notStored) {
                try signingKeys.extendedPublicKey(account: account, key: key, blockchainUid: "bitcoin") {
                    stored()
                    continuation.finish()
                }
            }

            for await _ in stream {}
        }

        #expect(source.readCount == 1)
    }
}

private struct StubSigner: IAccountSigner {
    let publicKeys: [Data]
    let capabilities = SignerCapabilities(requiresUserInteraction: false)

    func publicKeys(for _: [PublicKeyRequest], context _: SigningContext, initiation _: SecretInitiation) async throws -> [Data] {
        publicKeys
    }

    func sign(_: [SigningRequest], context _: SigningContext) async throws -> [Data] {
        []
    }
}

private struct StubSignerProvider: ISignerProvider {
    let signer: any IAccountSigner

    func signer(for _: Account) -> (any IAccountSigner)? {
        signer
    }
}
