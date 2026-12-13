import Foundation
import Testing
@testable import WalletCore
import ZODLSwiftWalletSDK

// Serialized: the last test moves the process-global NU8 height the others read.
@Suite(.serialized)
struct ZcashSaplingDepositTests {
    // NU8 activates on Testnet at 4,726,000. A transaction sent at tip 4,725,999 is mined in the
    // activation block at the earliest, so the refusal starts one block before the activation.
    @Test func closedFromTheBlockBeforeTestnetActivation() {
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_725_998, networkType: .testnet) == false)
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_725_999, networkType: .testnet) == true)
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_800_000, networkType: .testnet) == true)
    }

    @Test func unknownHeightRefusesNothing() {
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 0, networkType: .testnet) == false)
    }

    // Mainnet has no NU8 height yet (ZIP 280). Replace with the activation boundary once it is set.
    @Test func mainnetStaysOpenUntilItsHeightIsSet() {
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 9_000_000, networkType: .mainnet) == false)
    }

    // NU8 bridge: a runtime height moves the refusal boundary; clearing it restores ZIP 280's.
    @Test func runtimeHeightMovesTheBoundary() {
        defer { SDKSynchronizer.clearNU8ActivationHeight(for: .testnet) }

        #expect(SDKSynchronizer.setNU8ActivationHeight(4_720_144, for: .testnet))
        #expect(SDKSynchronizer.nu8ActivationHeight(for: .testnet) == 4_720_144)
        #expect(SDKSynchronizer.defaultNU8ActivationHeight(for: .testnet) == 4_726_000)
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_720_142, networkType: .testnet) == false)
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_720_143, networkType: .testnet) == true)

        #expect(SDKSynchronizer.setNU8ActivationHeight(-1, for: .testnet) == false)
        #expect(SDKSynchronizer.setNU8ActivationHeight(4_465_026, for: .testnet) == false)
        #expect(SDKSynchronizer.nu8ActivationHeight(for: .testnet) == 4_720_144)

        #expect(SDKSynchronizer.clearNU8ActivationHeight(for: .testnet))
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_725_998, networkType: .testnet) == false)
        #expect(ZcashAdapter.saplingDepositsClosed(latestHeight: 4_725_999, networkType: .testnet) == true)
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
