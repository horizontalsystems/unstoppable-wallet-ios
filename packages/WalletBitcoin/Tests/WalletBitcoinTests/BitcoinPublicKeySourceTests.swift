import Foundation
import HdWalletKit
import os
import Testing
@testable import WalletBitcoin
@testable import WalletCore

struct BitcoinPublicKeySourceTests {
    private let env: BitcoinSigningEnvironment
    private let keys: BitcoinAccountKeys

    init() throws {
        env = try BitcoinSigningEnvironment(accountType: BitcoinSigningFixture.mnemonic)
        keys = try #require(BitcoinAccountKeys.make(accountType: BitcoinSigningFixture.mnemonic, purpose: .bip84, coinType: 0))
    }

    private func expectedKey(account: Int) throws -> HDPublicKey {
        try BitcoinSigningFixture.wallet(purpose: .bip84).privateKey(account: account).publicKey()
    }

    private func source(load: @escaping @Sendable (KeyRef) async -> HDPublicKey?) -> BitcoinPublicKeySource {
        BitcoinPublicKeySource(keys: keys, stored: { [env] in env.publicKeyManager.extendedPublicKey(account: env.account, key: $0) }, load: load)
    }

    private func isEqual(_ lhs: HDPublicKey?, _ rhs: HDPublicKey) -> Bool {
        lhs?.raw == rhs.raw && lhs?.chainCode == rhs.chainCode
    }

    @Test(arguments: [0, 9])
    func storedAccountsEqualSeedDerivation(account: Int) throws {
        let source = source { _ in nil }

        #expect(try isEqual(source.accountPublicKey(account: account), expectedKey(account: account)))
        #expect(env.secretSource.readCount == 0)
    }

    @Test(.timeLimit(.minutes(1))) func missingAccountIsLoadedOnce() async throws {
        let loads = OSAllocatedUnfairLock(initialState: 0)
        let updates = OSAllocatedUnfairLock(initialState: 0)
        // holds the load until the kit has asked three times
        let (gate, openGate) = AsyncStream.makeStream(of: Void.self)
        let (updated, notify) = AsyncStream.makeStream(of: Void.self)
        let source = source { [env] key in
            loads.withLock { $0 += 1 }
            for await _ in gate {}
            return await env.loadExtendedPublicKey(key: key)
        }
        source.attach {
            updates.withLock { $0 += 1 }
            notify.yield()
        }
        let count = try env.storage.records(accountId: env.account.id).count

        #expect(source.accountPublicKey(account: 10) == nil)
        for _ in 0 ..< 3 {
            source.requestAccountPublicKey(account: 10)
        }
        openGate.finish()

        var iterator = updated.makeAsyncIterator()
        await iterator.next()

        #expect(loads.withLock { $0 } == 1)
        #expect(updates.withLock { $0 } == 1)
        #expect(env.secretSource.readCount == 1)
        #expect(try env.storage.records(accountId: env.account.id).count == count + 1)
        #expect(try isEqual(env.publicKeyManager.extendedPublicKey(account: env.account, key: keys.accountKey(account: 10)), expectedKey(account: 10)))
        #expect(try isEqual(source.accountPublicKey(account: 10), expectedKey(account: 10)))
    }

    /// The kit is not told: it does not wait for the key yet.
    @Test(.timeLimit(.minutes(1))) func lookAheadLoadsTheNextAccount() async throws {
        let updates = OSAllocatedUnfairLock(initialState: 0)
        let (updated, notify) = AsyncStream.makeStream(of: Void.self)
        let (loaded, finishLoad) = AsyncStream.makeStream(of: KeyRef.self)
        let source = source { [env] key in
            let publicKey = await env.loadExtendedPublicKey(key: key)
            finishLoad.yield(key)
            return publicKey
        }
        source.attach {
            updates.withLock { $0 += 1 }
            notify.yield()
        }

        #expect(source.accountPublicKey(account: 9) != nil)
        var loads = loaded.makeAsyncIterator()
        #expect(await loads.next() == keys.accountKey(account: 10))
        #expect(try isEqual(env.publicKeyManager.extendedPublicKey(account: env.account, key: keys.accountKey(account: 10)), expectedKey(account: 10)))

        // only the key the kit asks for is announced
        source.requestAccountPublicKey(account: 12)
        var iterator = updated.makeAsyncIterator()
        await iterator.next()
        #expect(updates.withLock { $0 } == 1)
    }

    @Test(.timeLimit(.minutes(1))) func failedLoadIsRetried() async throws {
        let loads = OSAllocatedUnfairLock(initialState: 0)
        let (updated, notify) = AsyncStream.makeStream(of: Void.self)
        let source = source { [env] key in
            let isFirst = loads.withLock {
                $0 += 1
                return $0 == 1
            }
            return isFirst ? nil : await env.loadExtendedPublicKey(key: key)
        }
        source.attach { notify.yield() }

        source.requestAccountPublicKey(account: 10)
        while loads.withLock({ $0 }) == 0 {
            await Task.yield()
        }
        #expect(source.accountPublicKey(account: 10) == nil)
        #expect(env.publicKeyManager.extendedPublicKey(account: env.account, key: keys.accountKey(account: 10)) == nil)

        // a request made before the failed load has ended joins it
        while loads.withLock({ $0 }) == 1 {
            source.requestAccountPublicKey(account: 10)
            await Task.yield()
        }

        var iterator = updated.makeAsyncIterator()
        await iterator.next()
        #expect(try isEqual(source.accountPublicKey(account: 10), expectedKey(account: 10)))
    }

    /// The kit asked for the key and does not ask again: the look-ahead that loads it later tells the kit.
    @Test(.timeLimit(.minutes(1))) func lookAheadAnnouncesAnAwaitedKey() async throws {
        let awaitedKey = keys.accountKey(account: 10)
        let loads = OSAllocatedUnfairLock(initialState: 0)
        let updates = OSAllocatedUnfairLock(initialState: 0)
        let (updated, notify) = AsyncStream.makeStream(of: Void.self)
        let source = source { [env] key in
            guard key == awaitedKey else {
                return await env.loadExtendedPublicKey(key: key)
            }

            let isFirst = loads.withLock {
                $0 += 1
                return $0 == 1
            }
            return isFirst ? nil : await env.loadExtendedPublicKey(key: key)
        }
        source.attach {
            updates.withLock { $0 += 1 }
            notify.yield()
        }

        source.requestAccountPublicKey(account: 10)
        // a look-ahead made before the failed load has ended joins it
        while loads.withLock({ $0 }) < 2 {
            #expect(source.accountPublicKey(account: 9) != nil)
            await Task.yield()
        }

        var iterator = updated.makeAsyncIterator()
        await iterator.next()
        #expect(try isEqual(source.accountPublicKey(account: 10), expectedKey(account: 10)))

        // a second announcement of the key would come before this one
        source.requestAccountPublicKey(account: 12)
        await iterator.next()
        #expect(updates.withLock { $0 } == 2)
        #expect(loads.withLock { $0 } == 2)
    }

    @Test func invalidDepthIsMissing() throws {
        let master = try BitcoinSigningFixture.wallet(purpose: .bip84).masterKey.publicKey()
        let source = BitcoinPublicKeySource(keys: keys, stored: { _ in master }, load: { _ in master })

        #expect(source.accountPublicKey(account: 0) == nil)
    }
}
