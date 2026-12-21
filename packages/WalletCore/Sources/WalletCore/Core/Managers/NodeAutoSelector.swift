import Combine
import Foundation
import HsToolKit

/// Generic "time to re-check" signal; the conforming class encapsulates its own
/// source composition (sync state, foreground, ...) so new sources never grow this contract.
public protocol IUpdateSignalProvider: AnyObject {
    var updateSignalPublisher: AnyPublisher<Void, Never> { get }
}

/// Chain-side operations behind the seam (analog: the Zcash migrator and its migration engine in
/// `packages/WalletZcash`); pingNodes() reports every node (nil responseTime = unreachable or chain-invalid) —
/// eligibility filtering is the selector's job.
public protocol INodeAutoSelectEngine: AnyObject {
    var autoSelectEnabled: Bool { get set }
    var currentNodeId: String { get }
    func pingNodes() async -> [NodeAutoSelector.PingResult]
    /// Switches the live adapter itself and persists WITHOUT firing the node-updated relay —
    /// the relay consumer would switch the adapter a second time (see INodeProvider).
    func switchNode(id: String) async throws
}

/// App-scoped orchestrator: fire → single-flight → probe → policy → switch; pacing lives in
/// the signal provider, and a nil provider degrades the chain to startup-only auto-select.
public class NodeAutoSelector {
    public struct PingResult {
        public let id: String
        public let responseTime: TimeInterval?
        public let height: UInt64
        /// False for a node that works but lacks something the chain wants from its nodes. Such a node is
        /// auto-selected only when no preferred one qualifies; the settings screen still shows it as working.
        public let isPreferred: Bool

        public init(id: String, responseTime: TimeInterval?, height: UInt64, isPreferred: Bool = true) {
            self.id = id
            self.responseTime = responseTime
            self.height = height
            self.isPreferred = isPreferred
        }
    }

    /// Nodes lagging more than this many blocks behind the best-known tip are never
    /// auto-selected, no matter how fast they respond.
    private static let heightLagThreshold: UInt64 = 10
    /// Only switch away from a working current node when the winner is meaningfully faster,
    /// so repeated pings don't flip-flop nodes over noise.
    private static let switchLatencyGain: TimeInterval = 0.1

    private let engine: INodeAutoSelectEngine
    private let reachabilityManager: ReachabilityManager
    private var cancellables: [AnyCancellable] = []

    private let lock = NSLock()
    private var probeInFlight = false

    public init(engine: INodeAutoSelectEngine, updateSignalProvider: IUpdateSignalProvider?, reachabilityManager: ReachabilityManager) {
        self.engine = engine
        self.reachabilityManager = reachabilityManager

        updateSignalProvider?.updateSignalPublisher
            .sink { [weak self] in
                Task { [weak self] in
                    await self?.probeAndSwitch()
                }
            }
            .store(in: &cancellables)
    }

    /// Picks the fastest reachable candidate that is not lagging behind the best-known tip, among the
    /// preferred nodes when any qualifies and among all of them otherwise.
    /// Returns nil when the current node should be kept (hysteresis) or no candidate qualifies.
    static func fastestNodeId(results: [PingResult], currentId: String) -> String? {
        let reachable = results.compactMap { result in
            result.responseTime.map { (id: result.id, responseTime: $0, height: result.height, isPreferred: result.isPreferred) }
        }

        guard let maxHeight = reachable.map(\.height).max() else { return nil }

        // Subtraction, not `height + threshold`: a height near UInt64.max would trap the
        // addition; maxHeight is the candidate maximum, so the difference cannot underflow.
        let fresh = reachable.filter { maxHeight - $0.height <= heightLagThreshold }
        let preferred = fresh.filter(\.isPreferred)
        // a current node that is not preferred is no candidate while a preferred one qualifies: the
        // hysteresis below then does not hold it
        let candidates = preferred.isEmpty ? fresh : preferred

        guard let fastest = candidates.min(by: { $0.responseTime < $1.responseTime }), fastest.id != currentId else { return nil }

        if let current = candidates.first(where: { $0.id == currentId }),
           current.responseTime <= fastest.responseTime + Self.switchLatencyGain
        {
            return nil
        }

        return fastest.id
    }

    public func autoSelectFastestNodeOnStartup() async {
        await probeAndSwitch()
    }

    private func probeAndSwitch() async {
        guard engine.autoSelectEnabled, reachabilityManager.isReachable, beginProbe() else { return }
        defer { endProbe() }

        // Snapshot before the probe: a manual selection landing mid-probe makes the result
        // stale — manual wins over auto, the probe outcome is discarded.
        let nodeIdBeforeProbe = engine.currentNodeId

        let results = await engine.pingNodes()

        guard engine.currentNodeId == nodeIdBeforeProbe, let winner = Self.fastestNodeId(results: results, currentId: nodeIdBeforeProbe) else { return }

        // A throw is a chain gate refusing right now (e.g. send in progress) — no retry here,
        // the next update signal or startup probe tries again.
        try? await engine.switchNode(id: winner)
    }

    private func beginProbe() -> Bool {
        lock.withLock {
            guard !probeInFlight else { return false }
            probeInFlight = true
            return true
        }
    }

    private func endProbe() {
        lock.withLock { probeInFlight = false }
    }
}
