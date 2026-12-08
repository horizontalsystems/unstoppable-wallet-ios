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
