import Combine
import Foundation
import Testing
@testable import WalletCore
import ZODLSwiftWalletSDK

private let nu7: ConsensusBranchID = 0x7719_0AD9
private let nu8: ConsensusBranchID = 0x42E1_3092

private let rocks = "zec.rocks"
private let stardust = "us.zec.stardust.rest"

private func sample(
    host: String = "zec.rocks",
    chainName: String = "main",
    tip: Int = 4_000_000,
    branchID: ConsensusBranchID? = nu7,
    upgradeName: String = "",
    upgradeHeight: UInt64 = 0,
    isStub: Bool = false
) -> ZcashNu8PingSample {
    ZcashNu8PingSample(
        host: host,
        chainName: chainName,
        tip: tip,
        branchID: branchID,
        upgradeName: upgradeName,
        upgradeHeight: upgradeHeight,
        isStub: isStub
    )
}

// The same answer from both mainnet hosts.
private func both(tip: Int = 4_000_000, branchID: ConsensusBranchID? = nu7, upgradeName: String = "", upgradeHeight: UInt64 = 0) -> [ZcashNu8PingSample] {
    [rocks, stardust].map { sample(host: $0, tip: tip, branchID: branchID, upgradeName: upgradeName, upgradeHeight: upgradeHeight) }
}

// Local rule: NU8 from `activation` on, NU7 before it.
private func local(_ activation: Int?) -> (Int) -> ConsensusBranchID? {
    { height in
        guard let activation else { return nu7 }
        return height >= activation ? nu8 : nu7
    }
}

private func decide(_ samples: [ZcashNu8PingSample], stored: Int? = nil, localNu8: Int? = nil) -> ZcashNu8Decision {
    ZcashNu8Policy.decide(samples: samples, hosts: ZcashNu8Policy.mainnetHosts, chainName: "main", stored: stored, localBranchAt: local(localNu8 ?? stored))
}

struct ZcashNu8PolicyTests {
    private let tip = 4_000_000

    @Test func sameAnnouncementFromBothHostsIsStored() {
        #expect(decide(both(upgradeName: "NU8", upgradeHeight: UInt64(tip + 10))) == .store(tip + 10))
        // the name is not interpreted, only compared
        #expect(decide(both(upgradeName: "whatever", upgradeHeight: UInt64(tip + 10))) == .store(tip + 10))
    }

    @Test func oneHostOrDisagreementChangesNothing() {
        #expect(decide([sample(host: rocks, upgradeName: "NU8", upgradeHeight: UInt64(tip + 10))]) == .keep)
        #expect(decide([
            sample(host: rocks, upgradeName: "NU8", upgradeHeight: UInt64(tip + 10)),
            sample(host: stardust, upgradeName: "NU8", upgradeHeight: UInt64(tip + 20)),
        ]) == .keep)
        #expect(decide([
            sample(host: rocks, upgradeName: "NU8", upgradeHeight: UInt64(tip + 10)),
            sample(host: stardust, upgradeName: "Nu8", upgradeHeight: UInt64(tip + 10)),
        ]) == .keep)
        #expect(decide([
            sample(host: rocks, upgradeName: "NU8", upgradeHeight: UInt64(tip + 10)),
            sample(host: stardust),
        ]) == .keep)
        // another host does not count
        #expect(decide([
            sample(host: rocks, upgradeName: "NU8", upgradeHeight: UInt64(tip + 10)),
            sample(host: "eu.zec.rocks", upgradeName: "NU8", upgradeHeight: UInt64(tip + 10)),
        ]) == .keep)
    }

    @Test func announcementAtOrBelowTheTipOrOutOfRangeIsIgnored() {
        #expect(decide(both(upgradeName: "NU8", upgradeHeight: UInt64(tip))) == .keep)
        #expect(decide(both(upgradeName: "NU8", upgradeHeight: UInt64.max)) == .keep)
        #expect(decide(both(upgradeName: "NU8", upgradeHeight: 0)) == .keep)
    }

    @Test func sameAnnouncementAsStoredKeeps_aRescheduleStores() {
        #expect(decide(both(upgradeName: "NU8", upgradeHeight: UInt64(tip + 10)), stored: tip + 10) == .keep)
        #expect(decide(both(upgradeName: "NU8", upgradeHeight: UInt64(tip + 30)), stored: tip + 10) == .store(tip + 30))
    }

    @Test func afterActivationTheNextUpgradeIsNotTakenForNu8() {
        #expect(decide(both(branchID: nu8, upgradeName: "NU9", upgradeHeight: UInt64(tip + 50_000)), stored: tip - 100) == .keep)
    }

    @Test func bothHostsOnNu8SetTheHeightToTheLowerTip() {
        let samples = [sample(host: rocks, tip: tip, branchID: nu8), sample(host: stardust, tip: tip - 3, branchID: nu8)]
        #expect(decide(samples) == .store(tip - 3))
        // a stored height in the future comes down to the tip
        #expect(decide(samples, stored: tip + 100) == .store(tip - 3))
        // a stored height already active stays
        #expect(decide(samples, stored: tip - 50) == .keep)
        // only one host on NU8 is no evidence
        #expect(decide([sample(host: rocks, tip: tip, branchID: nu8), sample(host: stardust, tip: tip, branchID: nu7)]) == .keep)
    }

    @Test func storedHeightBothHostsPassedWithoutNu8IsCleared() {
        #expect(decide(both(tip: tip, branchID: nu7), stored: tip - 10, localNu8: tip + 1) == .clear)
        #expect(decide(both(tip: tip, branchID: nu7), stored: tip + 10) == .keep)
    }

    @Test func emptyFieldsChangeNothing() {
        #expect(decide(both()) == .keep)
        #expect(decide(both(), stored: tip + 10) == .keep)
        #expect(decide([]) == .keep)
    }

    @Test func stubIsAcceptedBelowTheTip() {
        let stub = sample(host: "nu8.valargroup.dev", chainName: "test", tip: tip, branchID: nu8, upgradeName: "NU8", upgradeHeight: 3_900_000, isStub: true)
        let decision = ZcashNu8Policy.decide(samples: [stub], hosts: ["nu8.valargroup.dev"], chainName: "test", stored: nil, localBranchAt: local(nil))
        #expect(decision == .store(3_900_000))
    }
}

private final class FakeApplier: IZcashNu8HeightApplier {
    var compiled: [NetworkType: Int] = [:]
    var override: [NetworkType: Int] = [:]
    var minimum = 1

    func set(height: Int, networkType: NetworkType) -> Bool {
        guard height >= minimum else { return false }
        override[networkType] = height
        return true
    }

    func clear(networkType: NetworkType) {
        override[networkType] = nil
    }

    func effectiveHeight(networkType: NetworkType) -> Int? {
        override[networkType] ?? compiled[networkType]
    }

    func compiledHeight(networkType: NetworkType) -> Int? {
        compiled[networkType]
    }

    func branchID(at height: Int, networkType: NetworkType) -> ConsensusBranchID? {
        guard let activation = effectiveHeight(networkType: networkType) else { return nu7 }
        return height >= activation ? nu8 : nu7
    }
}

struct ZcashNu8ActivationManagerTests {
    private let defaults: UserDefaults
    private let applier = FakeApplier()

    init() {
        let suite = "ZcashNu8ActivationManagerTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    private func manager(discoveryEnabled: Bool = true, stub: [String: (name: String, height: Int)] = [:]) -> ZcashNu8ActivationManager {
        ZcashNu8ActivationManager(store: defaults, applier: applier, discoveryEnabled: discoveryEnabled, stub: stub)
    }

    private func announce(_ height: Int, tip: Int = 4_000_000) -> [ZcashNu8PingSample] {
        both(tip: tip, upgradeName: "NU8", upgradeHeight: UInt64(height))
    }

    @Test func acceptedHeightIsAppliedStoredAndRestoredAfterRestart() {
        let first = manager()
        var changes: [NetworkType] = []
        let cancellable = first.heightChangedPublisher.sink { changes.append($0) }
        first.observe(samples: announce(4_010_000), networkType: .mainnet)
        cancellable.cancel()

        #expect(applier.override[.mainnet] == 4_010_000)
        #expect(changes == [.mainnet])

        applier.override = [:]
        manager().applyStored()
        #expect(applier.override[.mainnet] == 4_010_000)
        #expect(applier.override[.testnet] == nil)
    }

    @Test func compiledHeightWinsAndErasesTheStoredOne() {
        manager().observe(samples: announce(4_010_000), networkType: .mainnet)
        applier.compiled[.mainnet] = 4_020_000

        let next = manager()
        next.applyStored()
        #expect(applier.override[.mainnet] == nil)
        #expect(applier.effectiveHeight(networkType: .mainnet) == 4_020_000)

        next.observe(samples: announce(4_030_000), networkType: .mainnet)
        #expect(applier.override[.mainnet] == nil)

        applier.compiled[.mainnet] = nil
        manager().applyStored()
        #expect(applier.override[.mainnet] == nil)
    }

    @Test func disabledDiscoveryAppliesNothingButKeepsTheStoredHeight() {
        manager().observe(samples: announce(4_010_000), networkType: .mainnet)
        applier.override = [:]

        let off = manager(discoveryEnabled: false)
        off.applyStored()
        off.observe(samples: announce(4_030_000), networkType: .mainnet)
        #expect(applier.override[.mainnet] == nil)

        manager().applyStored()
        #expect(applier.override[.mainnet] == 4_010_000)
    }

    @Test func heightTheCoreRefusesIsNotStored() {
        applier.minimum = 4_050_000
        manager().observe(samples: announce(4_010_000), networkType: .mainnet)
        #expect(applier.override[.mainnet] == nil)

        applier.minimum = 1
        manager().applyStored()
        #expect(applier.override[.mainnet] == nil)
    }

    @Test func activationCrossing() {
        let manager = manager()
        let activation = 4_000_100

        manager.observe(samples: announce(activation, tip: 4_000_000), networkType: .mainnet)
        for tip in [4_000_000, activation - 2, activation - 1, activation, activation + 1] {
            let branch = applier.branchID(at: tip + 1, networkType: .mainnet)
            #expect(branch == (tip + 1 >= activation ? nu8 : nu7))
        }

        // after activation the fields are empty and the servers report NU8: nothing moves
        manager.observe(samples: both(tip: activation + 5, branchID: nu8), networkType: .mainnet)
        #expect(applier.override[.mainnet] == activation)
    }

    @Test func missedAnnouncementIsRecoveredFromTheBranchId() {
        let manager = manager()
        manager.observe(samples: both(tip: 4_000_500, branchID: nu8), networkType: .mainnet)
        #expect(applier.override[.mainnet] == 4_000_500)
    }

    @Test func stubAnswersOnlyForTestnetAndAllowsTheCompiledTestnetHeight() {
        applier.compiled[.testnet] = 4_726_000
        let manager = manager(stub: ["nu8.valargroup.dev": ("NU8", 4_720_144)])
        let result = SDKSynchronizer.EndpointPingResult(
            endpoint: LightWalletEndpoint(address: "nu8.valargroup.dev", port: 443),
            responseTime: 0.1,
            blockHeight: 4_727_000,
            estimatedHeight: 4_727_000,
            chainName: "test",
            saplingActivationHeight: ZcashNetworkBuilder.network(for: .testnet).constants.saplingActivationHeight,
            consensusBranchID: "42e13092"
        )
        manager.observe(results: [result], networkType: .testnet)
        #expect(applier.override[.testnet] == 4_720_144)

        manager.reset()
        #expect(applier.override[.testnet] == nil)
    }

    @Test func withoutTheStubCompiledTestnetHeightWins() {
        applier.compiled[.testnet] = 4_726_000
        let manager = manager()
        #expect(manager.hosts(networkType: .testnet).isEmpty)
        manager.observe(samples: [sample(chainName: "test", tip: 4_727_000, branchID: nu8)], networkType: .testnet)
        #expect(applier.override[.testnet] == nil)
    }

    @Test func mainnetAsksTheTwoHostsUntilTheHeightIsCompiledIn() {
        #expect(manager().hosts(networkType: .mainnet) == ZcashNu8Policy.mainnetHosts)
        applier.compiled[.mainnet] = 4_020_000
        #expect(manager().hosts(networkType: .mainnet).isEmpty)
        #expect(manager(discoveryEnabled: false).hosts(networkType: .mainnet).isEmpty)
    }

    @Test func releaseBuildsCarryNoStub() {
        #if !ZCASH_NU8_STUB
            #expect(ZcashNu8ActivationManager.defaultStub.isEmpty)
        #endif
    }
}
