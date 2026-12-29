import Foundation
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

        #expect(await manager.load(key: key, signer: signer, context: context) == false)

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
