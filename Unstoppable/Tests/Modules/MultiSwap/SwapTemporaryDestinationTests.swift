import MarketKit
import Testing
@testable import WalletCore

/// A generated swap destination is cached per account between previews; after an account switch inside that
/// window the cached address of the previous account must never be named.
struct SwapTemporaryDestinationTests {
    private static let temporaryOfA = DestinationHelper.Destination(address: "t1AccountA", type: .nonExisting, accountId: "account-a")

    @Test func temporaryOfActiveAccountIsUsed() {
        let usable = DestinationHelper.usableTemporary(Self.temporaryOfA, activeAccountId: "account-a")
        #expect(usable?.address == "t1AccountA")
    }

    @Test func temporaryOfAnotherAccountIsDropped() {
        #expect(DestinationHelper.usableTemporary(Self.temporaryOfA, activeAccountId: "account-b") == nil)
    }

    @Test func temporaryWithoutActiveAccountIsDropped() {
        #expect(DestinationHelper.usableTemporary(Self.temporaryOfA, activeAccountId: nil) == nil)
    }

    @Test func temporaryWithoutAccountIsDropped() {
        let unbound = DestinationHelper.Destination(address: "t1Unbound", type: .nonExisting)
        #expect(DestinationHelper.usableTemporary(unbound, activeAccountId: "account-a") == nil)
    }

    @Test func noTemporaryStaysNil() {
        #expect(DestinationHelper.usableTemporary(nil, activeAccountId: "account-a") == nil)
    }
}

/// The builder's cache files a generated destination under the account it was derived for.
struct USwapTemporaryDestinationCacheTests {
    @Test func storedDestinationIsReturnedOnlyForItsAccount() {
        let cache = USwapTemporaryDestinationCache()
        cache.store(DestinationHelper.Destination(address: "t1AccountA", type: .nonExisting, accountId: "account-a"), blockchainType: .zcash, shielded: false)

        let ofA = cache.temporary(accountId: "account-a", blockchainType: .zcash, shielded: false)
        #expect(ofA?.address == "t1AccountA")
        #expect(ofA?.type == .nonExisting)
        #expect(ofA?.accountId == "account-a")
        #expect(cache.temporary(accountId: "account-b", blockchainType: .zcash, shielded: false) == nil)
        #expect(cache.temporary(accountId: nil, blockchainType: .zcash, shielded: false) == nil)
    }

    @Test func destinationIsFiledUnderTheAccountItWasDerivedFor() {
        let cache = USwapTemporaryDestinationCache()
        _ = cache.temporary(accountId: "account-a", blockchainType: .zcash, shielded: false)
        cache.store(DestinationHelper.Destination(address: "t1AccountB", type: .nonExisting, accountId: "account-b"), blockchainType: .zcash, shielded: false)

        #expect(cache.temporary(accountId: "account-a", blockchainType: .zcash, shielded: false) == nil)
        #expect(cache.temporary(accountId: "account-b", blockchainType: .zcash, shielded: false)?.address == "t1AccountB")
    }

    @Test func existingAndUnboundDestinationsAreNotStored() {
        let cache = USwapTemporaryDestinationCache()
        cache.store(DestinationHelper.Destination(address: "t1Existing", type: .existing, accountId: "account-a"), blockchainType: .zcash, shielded: false)
        cache.store(DestinationHelper.Destination(address: "t1Unbound", type: .nonExisting), blockchainType: .zcash, shielded: false)

        #expect(cache.temporary(accountId: "account-a", blockchainType: .zcash, shielded: false) == nil)
    }

    @Test func shieldedAndTransparentEntriesDoNotMix() {
        let cache = USwapTemporaryDestinationCache()
        cache.store(DestinationHelper.Destination(address: "t1Transparent", type: .nonExisting, accountId: "account-a"), blockchainType: .zcash, shielded: false)
        cache.store(DestinationHelper.Destination(address: "u1Unified", type: .nonExisting, accountId: "account-a"), blockchainType: .zcash, shielded: true)

        #expect(cache.temporary(accountId: "account-a", blockchainType: .zcash, shielded: false)?.address == "t1Transparent")
        #expect(cache.temporary(accountId: "account-a", blockchainType: .zcash, shielded: true)?.address == "u1Unified")
    }
}
