import Combine
import Foundation
import HsToolKit
import ZODLSwiftWalletSDK

// NU8 bridge: the NU8 activation height while ZIP 280 leaves the mainnet one TBD. A height
// compiled into the Rust core wins and switches this off; otherwise two nodes of different
// operators supply it, and only when they agree — the pending upgrade (upgradeName/upgradeHeight)
// before activation, the NU8 branch id at their tip after it (the exact height no longer matters
// then: NU8 differs from NU7 only in the branch id).
// Spec: docs/specs/2026-12-12-nu8-activation-height-runtime.md

protocol IZcashNu8HeightApplier {
    func set(height: Int, networkType: NetworkType) -> Bool
    func clear(networkType: NetworkType)
    func effectiveHeight(networkType: NetworkType) -> Int?
    func compiledHeight(networkType: NetworkType) -> Int?
    func branchID(at height: Int, networkType: NetworkType) -> ConsensusBranchID?
}

struct ZcashSdkNu8HeightApplier: IZcashNu8HeightApplier {
    func set(height: Int, networkType: NetworkType) -> Bool {
        SDKSynchronizer.setNU8ActivationHeight(height, for: networkType)
    }

    func clear(networkType: NetworkType) {
        SDKSynchronizer.clearNU8ActivationHeight(for: networkType)
    }

    func effectiveHeight(networkType: NetworkType) -> Int? {
        SDKSynchronizer.nu8ActivationHeight(for: networkType)
    }

    func compiledHeight(networkType: NetworkType) -> Int? {
        SDKSynchronizer.defaultNU8ActivationHeight(for: networkType)
    }

    func branchID(at height: Int, networkType: NetworkType) -> ConsensusBranchID? {
        SDKSynchronizer.consensusBranchID(at: height, networkType: networkType)
    }
}

// One lightwalletd answer, reduced to what the policy reads.
struct ZcashNu8PingSample: Equatable {
    let host: String
    let chainName: String
    let tip: Int
    let branchID: ConsensusBranchID?
    let upgradeName: String
    let upgradeHeight: UInt64
    var isStub = false
}

enum ZcashNu8Decision: Equatable {
    case keep
    case store(Int)
    case clear
}

enum ZcashNu8Policy {
    static let nu8BranchID: ConsensusBranchID = ZcashSDK.nu8ConsensusBranchID
    // two operators: one running a pre-release build with a tentative height cannot set it alone
    static let mainnetHosts = ["zec.rocks", "us.zec.stardust.rest"]

    static func decide(
        samples: [ZcashNu8PingSample],
        hosts: [String],
        chainName: String,
        stored: Int?,
        localBranchAt: (Int) -> ConsensusBranchID?
    ) -> ZcashNu8Decision {
        let answers = hosts.compactMap { host in samples.first { $0.host == host && $0.chainName == chainName } }
        guard let first = answers.first, answers.count == hosts.count else { return .keep }
        let tip = answers.map(\.tip).min() ?? first.tip

        // Before activation: every host reports the same pending upgrade at the same height. Once NU8
        // is active here, the fields announce the upgrade after it and are ignored.
        let announcing = !first.upgradeName.isEmpty && first.upgradeHeight > 0 && first.upgradeHeight < UInt64(UInt32.max)
            && answers.allSatisfy { $0.upgradeName == first.upgradeName && $0.upgradeHeight == first.upgradeHeight }
        if announcing, first.isStub || (Int(first.upgradeHeight) > tip && (stored ?? .max) > tip) {
            let height = Int(first.upgradeHeight)
            return height == stored ? .keep : .store(height)
        }

        // After activation the fields are empty: every host serves NU8 at its tip.
        if answers.allSatisfy({ $0.branchID == nu8BranchID }), localBranchAt(tip) != nu8BranchID {
            return .store(tip)
        }

        // A stored height every host has passed without switching to NU8 was wrong.
        if let stored, stored <= tip, answers.allSatisfy({ $0.branchID != nil && $0.branchID != nu8BranchID }) {
            return .clear
        }

        return .keep
    }
}

class ZcashNu8ActivationManager {
    private static let keyPrefix = "zcash-nu8-activation-height-"

    private let store: UserDefaults
    private let applier: IZcashNu8HeightApplier
    private let discoveryEnabled: Bool
    private let stub: [String: (name: String, height: Int)]
    private let logger: HsToolKit.Logger?
    private let lock = NSLock()

    private let heightChangedSubject = PassthroughSubject<NetworkType, Never>()

    init(
        store: UserDefaults = .standard,
        applier: IZcashNu8HeightApplier = ZcashSdkNu8HeightApplier(),
        discoveryEnabled: Bool = AppConfig.zcashNu8ServerDiscovery,
        stub: [String: (name: String, height: Int)] = ZcashNu8ActivationManager.defaultStub,
        logger: HsToolKit.Logger? = nil
    ) {
        self.store = store
        self.applier = applier
        self.discoveryEnabled = discoveryEnabled
        self.stub = stub
        self.logger = logger
    }

    var heightChangedPublisher: AnyPublisher<NetworkType, Never> {
        heightChangedSubject.eraseToAnyPublisher()
    }

    // Stand builds only: a test network that is already past NU8 reports empty fields 16/17,
    // so the stand answers for it. Enable by defining ZCASH_NU8_STUB in WalletCore's Package.swift.
    static var defaultStub: [String: (name: String, height: Int)] {
        #if ZCASH_NU8_STUB
            ["nu8.valargroup.dev": ("NU8", 4_720_144)]
        #else
            [:]
        #endif
    }

    private var stubEnabled: Bool {
        !stub.isEmpty
    }

    private static func key(_ networkType: NetworkType) -> String {
        keyPrefix + networkType.chainName
    }

    private func stored(_ networkType: NetworkType) -> Int? {
        store.object(forKey: Self.key(networkType)) as? Int
    }

    private func setStored(_ height: Int?, _ networkType: NetworkType) {
        if let height {
            store.set(height, forKey: Self.key(networkType))
        } else {
            store.removeObject(forKey: Self.key(networkType))
        }
    }

    // A compiled-in height is the hardcode: it beats anything a server said.
    private func serverPathOpen(_ networkType: NetworkType) -> Bool {
        guard discoveryEnabled else { return false }
        return stubEnabled || applier.compiledHeight(networkType: networkType) == nil
    }

    // The hosts to ask; none when the height is compiled in or discovery is off. Testnet has a
    // compiled height, so only a stand build asks there, and only its stub host.
    func hosts(networkType: NetworkType) -> [String] {
        guard lock.withLock({ serverPathOpen(networkType) }) else { return [] }
        return networkType == .mainnet ? ZcashNu8Policy.mainnetHosts : Array(stub.keys)
    }

    func applyStored() {
        lock.withLock {
            for networkType in [NetworkType.mainnet, .testnet] {
                applyLocked(networkType)
            }
        }
    }

    private func applyLocked(_ networkType: NetworkType) {
        guard serverPathOpen(networkType) else {
            if discoveryEnabled {
                setStored(nil, networkType)
            }
            applier.clear(networkType: networkType)
            log(networkType, source: "rust")
            return
        }

        if let height = stored(networkType), applier.set(height: height, networkType: networkType) {
            log(networkType, source: "stored")
        } else {
            applier.clear(networkType: networkType)
        }
    }

    func observe(results: [SDKSynchronizer.EndpointPingResult], networkType: NetworkType) {
        let samples = results.map { result in
            var upgradeName = result.upgradeName
            var upgradeHeight = result.upgradeHeight
            var isStub = false
            if networkType == .testnet, upgradeName.isEmpty, let entry = stub[result.endpoint.host] {
                (upgradeName, upgradeHeight, isStub) = (entry.name, UInt64(entry.height), true)
                logger?.log(level: .error, message: "NU8 stub answers for \(result.endpoint.host): \(entry.height)", save: true)
            }

            return ZcashNu8PingSample(
                host: result.endpoint.host,
                chainName: result.chainName,
                tip: result.blockHeight,
                branchID: ConsensusBranchID.fromString(result.consensusBranchID),
                upgradeName: upgradeName,
                upgradeHeight: upgradeHeight,
                isStub: isStub
            )
        }

        observe(samples: samples, networkType: networkType)
    }

    func observe(samples: [ZcashNu8PingSample], networkType: NetworkType) {
        let changed: Bool = lock.withLock {
            guard serverPathOpen(networkType) else { return false }

            let decision = ZcashNu8Policy.decide(
                samples: samples,
                hosts: networkType == .mainnet ? ZcashNu8Policy.mainnetHosts : Array(stub.keys),
                chainName: networkType.chainName,
                stored: stored(networkType),
                localBranchAt: { [applier] in applier.branchID(at: $0, networkType: networkType) }
            )

            switch decision {
            case .keep:
                return false
            case let .store(height):
                guard applier.set(height: height, networkType: networkType) else { return false }
                setStored(height, networkType)
                log(networkType, source: samples.contains(where: \.isStub) ? "stub" : "server")
                return true
            case .clear:
                setStored(nil, networkType)
                applier.clear(networkType: networkType)
                log(networkType, source: "cleared")
                return true
            }
        }

        if changed {
            heightChangedSubject.send(networkType)
        }
    }

    // Stand builds only: forget what servers said, back to the compiled-in height.
    func reset() {
        lock.withLock {
            for networkType in [NetworkType.mainnet, .testnet] {
                setStored(nil, networkType)
                applier.clear(networkType: networkType)
            }
        }
    }

    private func log(_ networkType: NetworkType, source: String) {
        let effective = applier.effectiveHeight(networkType: networkType)
        var message = "NU8 source=\(source) net=\(networkType.chainName) effective=\(effective.map(String.init) ?? "nil")"
        if let effective {
            let before = applier.branchID(at: effective - 1, networkType: networkType).map { String(format: "%08x", $0) } ?? "nil"
            let at = applier.branchID(at: effective, networkType: networkType).map { String(format: "%08x", $0) } ?? "nil"
            message += " branch@h-1=\(before) branch@h=\(at)"
        }
        logger?.log(level: .error, message: message, save: true)
    }
}
