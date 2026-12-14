import Testing
@testable import WalletCore

/// How the Recents tab of the address page labels and orders the recently sent addresses.
struct RecentAddressesTests {
    @Test func contactBeatsWalletBeatsAddress() {
        let items = RecentAddresses.items(
            addresses: ["addr-both", "addr-wallet", "addr-plain"],
            contacts: [(name: "Esso", address: "addr-both")],
            wallets: [(name: "Wallet 1", address: "addr-both"), (name: "Wallet 2", address: "addr-wallet")]
        )

        #expect(items == [
            RecentAddresses.Item(address: "addr-both", name: "Esso", kind: .contact),
            RecentAddresses.Item(address: "addr-wallet", name: "Wallet 2", kind: .wallet),
            RecentAddresses.Item(address: "addr-plain", name: nil, kind: .address),
        ])
    }

    @Test func matchesCaseInsensitively() {
        let items = RecentAddresses.items(
            addresses: ["0xABCDEF", "0x123456"],
            contacts: [(name: "Esso", address: "0xabcdef")],
            wallets: [(name: "Wallet 1", address: "0x123456".uppercased())]
        )

        #expect(items.map(\.kind) == [.contact, .wallet])
        #expect(items.map(\.address) == ["0xABCDEF", "0x123456"])
    }

    @Test func namelessContactFallsThroughToWallet() {
        let items = RecentAddresses.items(
            addresses: ["addr-a", "addr-b"],
            contacts: [(name: nil, address: "addr-a"), (name: "", address: "addr-b")],
            wallets: [(name: "Wallet 1", address: "addr-a")]
        )

        #expect(items == [
            RecentAddresses.Item(address: "addr-a", name: "Wallet 1", kind: .wallet),
            RecentAddresses.Item(address: "addr-b", name: nil, kind: .address),
        ])
    }

    @Test func keepsOrder() {
        let items = RecentAddresses.items(
            addresses: ["addr-c", "addr-a", "addr-b"],
            contacts: [(name: "A", address: "addr-a")],
            wallets: [(name: "B", address: "addr-b")]
        )

        #expect(items.map(\.address) == ["addr-c", "addr-a", "addr-b"])
    }

    @Test func dropsDuplicatesKeepingNewest() {
        let items = RecentAddresses.items(
            addresses: ["0xAbC", "addr-b", "0xabc", "addr-b"],
            contacts: [],
            wallets: []
        )

        #expect(items.map(\.address) == ["0xAbC", "addr-b"])
    }
}
