import Combine
import Foundation
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

struct ZcashSaplingDepositTests {
    /// NU8 activates on Testnet at 4,726,000. A transaction sent at tip 4,725,999 is mined in the
    /// activation block at the earliest, so the refusal starts one block before the activation.
    @Test func closedFromTheBlockBeforeTestnetActivation() {
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_725_998, networkType: .testnet) == false)
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_725_999, networkType: .testnet) == true)
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_800_000, networkType: .testnet) == true)
    }

    @Test func mainnetAndTestnetUseCompiledHeights() {
        for (network, height) in [(NetworkType.mainnet, 3_685_000), (.testnet, 4_726_000)] {
            #expect(SDKSynchronizer.consensusBranchID(at: height - 1, networkType: network) == 0x7719_0AD9)
            #expect(!ZcashAdapter.saplingDepositsClosed(latestHeight: 0, networkType: network))
            #expect(!ZcashAdapter.saplingDepositsClosed(latestHeight: height - 2, networkType: network))
            #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: height - 1, networkType: network))
            for block in [height, height + 1, 10_000_000] {
                #expect(SDKSynchronizer.consensusBranchID(at: block, networkType: network) == 0x42E1_3092)
                #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: block, networkType: network))
            }
        }
    }

    @Test func onlyOrchardCanBeDisplayedAsShielded() throws {
        let orchard = try UnifiedAddress(encoding: Self.orchardUA, network: .testnet)
        #expect(try ZcashAdapter.orchardOnly(orchard) == orchard)
        for encoded in [Self.saplingUA, Self.saplingOrchardUA] {
            let address = try UnifiedAddress(encoding: encoded, network: .testnet)
            #expect(throws: (any Error).self) { try ZcashAdapter.orchardOnly(address) }
        }
    }

    // Testnet receivers: Sapling from a ztestsapling address, Orchard from a Vizor wallet's address;
    // the two Unified Addresses are built from them (ZIP 316).
    private static let sapling = "ztestsapling1ctuamfer5xjnnrdr3xdazenljx0mu0gutcf9u9e74tr2d3jwjnt0qllzxaplu54hgc2tyjdc2p6"
    private static let orchardUA = "utest1qe5x04ehcxfzc2tv23ydngt4e0ukvm2k5ag7mdkux2346rrexpu8074el039fw7mredr2sfjw28gd0l34qph3806jrmthjkrcqdv4eqs"
    private static let saplingUA = "utest1t90h89wan09kt5rwux5eznx8qt4j9fuwxjk4z7q9xruzwwsjtt62w2arvyrdj9hkf9uekusd4xywtxczuzu0mfln0t35t6gm05xyc6j4"
    private static let saplingOrchardUA = "utest1cfg9pnyp400pxt6vz537gvnzla7d5sgsqr2xaa43wdmqfxcqjjcz23srk8q2zpwcnu3xc6ajpeqk4dw4p50kq8ggpd77qyqwsvgxjm9zfgteyx0qghu2gr89977lsj22fjk6s4g3gqcty5nre8xj2zgkydp08padzkerz8uchc42vrx2"

    private func recipient(_ address: String) throws -> Recipient {
        try Recipient(address, network: .testnet)
    }

    @Test func saplingOnlyMeansNoOrchardReceiver() throws {
        #expect(try ZcashAdapter.isSaplingOnly(recipient(Self.sapling)))
        #expect(try ZcashAdapter.isSaplingOnly(recipient(Self.saplingUA)))
        #expect(try !ZcashAdapter.isSaplingOnly(recipient(Self.saplingOrchardUA)))
        #expect(try !ZcashAdapter.isSaplingOnly(recipient(Self.orchardUA)))
    }

    @Test func sendPathRefusesSaplingOnlyRecipientsFromNu8() throws {
        for address in [Self.sapling, Self.saplingUA] {
            #expect(throws: Never.self) {
                try ZcashAdapter.checkSaplingDeposit(to: recipient(address), latestHeight: 4_725_998, networkType: .testnet)
            }
            #expect(throws: (any Error).self) {
                try ZcashAdapter.checkSaplingDeposit(to: recipient(address), latestHeight: 4_725_999, networkType: .testnet)
            }
        }
        #expect(throws: Never.self) {
            try ZcashAdapter.checkSaplingDeposit(to: recipient(Self.saplingOrchardUA), latestHeight: 4_800_000, networkType: .testnet)
        }
    }

    @Test func swapRecipientRefusesSaplingOnlyAlready() throws {
        let network = ZcashNetworkBuilder.network(for: .testnet)
        let swap = ZcashAddressValidator(network: network, saplingOnlyRule: .always)
        let send = ZcashAddressValidator(network: network, saplingOnlyRule: .fromNu8(latestHeight: { 4_000_000 }))

        for address in [Self.sapling, Self.saplingUA] {
            #expect(throws: (any Error).self) { try swap.validate(address: address) }
            #expect(throws: Never.self) { try send.validate(address: address) }
        }
        #expect(throws: Never.self) { try swap.validate(address: Self.saplingOrchardUA) }
        #expect(throws: Never.self) { try swap.validate(address: Self.orchardUA) }
    }
}

@MainActor
struct ZcashShieldedAddressTests {
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 200 {
            if condition() {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        try #require(condition())
    }

    @Test func menuKeepsOneResultAndScreenRequestsItsOwnAddress() async throws {
        let events = CurrentValueSubject<ZcashShieldedAddress.Readiness, Never>(.waiting)
        let menu = ZcashShieldedAddress()
        var requests = 0
        menu.bind(to: events) {
            requests += 1
            return "menu-\(requests)"
        }
        #expect(menu.state.isLoading)
        events.send(.prepared)
        try await waitUntil { menu.state.data != nil }
        events.send(.syncing)
        events.send(.synced)
        let screen = ZcashShieldedAddress()
        screen.bind(to: events) {
            requests += 1
            return "screen-\(requests)"
        }
        try await waitUntil { screen.state.data != nil }
        #expect(menu.state.data == "menu-1")
        #expect(screen.state.data == "screen-2")
        #expect(requests == 2)
    }

    @Test func failedGenerationDoesNotPublishAFallbackAndRetriesOnReadiness() async throws {
        let events = CurrentValueSubject<ZcashShieldedAddress.Readiness, Never>(.prepared)
        let address = ZcashShieldedAddress()
        var attempts = 0
        address.bind(to: events) {
            attempts += 1
            if attempts == 1 {
                throw CancellationError()
            }
            return "ready"
        }

        try await waitUntil { !address.state.isLoading }
        #expect(address.state.data == nil)
        events.send(.prepared)
        events.send(.syncing)
        try await waitUntil { address.state.data != nil }
        #expect(address.state.data == "ready")
        #expect(attempts == 2)
    }

    @Test func failedGenerationRetriesWhenReadinessReturnsToItsStartingValue() async throws {
        let events = CurrentValueSubject<ZcashShieldedAddress.Readiness, Never>(.syncing)
        let address = ZcashShieldedAddress()
        var attempts = 0
        address.bind(to: events) {
            attempts += 1
            if attempts == 1 {
                events.send(.synced)
                events.send(.syncing)
                // Let both readiness events reach the main queue before the request fails.
                await withCheckedContinuation { continuation in
                    DispatchQueue.main.async { continuation.resume() }
                }
                throw ZcashWalletError.noReceiveAddress
            }
            return "ready"
        }

        try await waitUntil { !address.state.isLoading }
        #expect(address.state.data == "ready")
        #expect(attempts == 2)
    }

    @Test func removedAdapterCannotPublishLateResults() async throws {
        let events = CurrentValueSubject<ZcashShieldedAddress.Readiness, Never>(.prepared)
        let address = ZcashShieldedAddress()
        var late: CheckedContinuation<String, Never>?
        address.bind(to: events) {
            await withCheckedContinuation { late = $0 }
        }
        try await waitUntil { late != nil }
        events.send(.failed)
        try await waitUntil { !address.state.isLoading }
        late?.resume(returning: "stale")
        await Task.yield()
        #expect(address.state.data == nil)
    }
}
