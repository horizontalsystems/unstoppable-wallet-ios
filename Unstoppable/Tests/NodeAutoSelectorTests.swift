import Foundation
import Testing
@testable import WalletCore

struct NodeAutoSelectorTests {
    private func result(_ id: String, time: TimeInterval, height: UInt64) -> NodeAutoSelector.PingResult {
        NodeAutoSelector.PingResult(id: id, responseTime: time, height: height)
    }

    // MARK: - fastestNodeId policy

    @Test func emptyCandidatesYieldNothing() {
        let winner = NodeAutoSelector.fastestNodeId(results: [], currentId: "a")
        #expect(winner == nil)
    }

    @Test func picksFastestCandidate() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: 100), result("b", time: 0.2, height: 100)],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    @Test func laggingNodeIsNeverSelected() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: 100), result("b", time: 0.1, height: 89)],
            currentId: "a"
        )
        #expect(winner == nil)
    }

    @Test func lagBoundaryIsInclusive() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: 100), result("b", time: 0.1, height: 90)],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    @Test func hugeHeightDoesNotTrap() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: UInt64.max), result("b", time: 0.1, height: 100)],
            currentId: "a"
        )
        #expect(winner == nil)
    }

    @Test func fastestEqualsCurrentYieldsNothing() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.2, height: 100), result("b", time: 0.5, height: 100)],
            currentId: "a"
        )
        #expect(winner == nil)
    }

    @Test func hysteresisKeepsComparableCurrent() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.25, height: 100), result("b", time: 0.2, height: 100)],
            currentId: "a"
        )
        #expect(winner == nil)
    }

    @Test func meaningfullyFasterNodeWins() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: 100), result("b", time: 0.2, height: 100)],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    @Test func deadCurrentIsSwitchedAwayFrom() {
        // current node absent from candidates (unreachable): hysteresis must not apply
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("b", time: 0.9, height: 100)],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    // MARK: - Unreachable results (nil responseTime)

    @Test func unreachableNodeIsNeverSelected() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: 100), NodeAutoSelector.PingResult(id: "b", responseTime: nil, height: 100)],
            currentId: "a"
        )
        #expect(winner == nil)
    }

    @Test func unreachableHeightDoesNotRaiseTheTip() {
        // A dead node's height must not push reachable nodes past the lag threshold
        let winner = NodeAutoSelector.fastestNodeId(
            results: [
                NodeAutoSelector.PingResult(id: "x", responseTime: nil, height: UInt64.max),
                result("a", time: 0.5, height: 100),
                result("b", time: 0.2, height: 100),
            ],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    @Test func unreachableCurrentGetsNoHysteresis() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [NodeAutoSelector.PingResult(id: "a", responseTime: nil, height: 100), result("b", time: 0.9, height: 100)],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    // MARK: - preferred nodes

    private func result(_ id: String, time: TimeInterval, height: UInt64, preferred: Bool) -> NodeAutoSelector.PingResult {
        NodeAutoSelector.PingResult(id: id, responseTime: time, height: height, isPreferred: preferred)
    }

    @Test func aPreferredNodeWinsOverAFasterOneThatIsNot() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.1, height: 100, preferred: false), result("b", time: 0.5, height: 100, preferred: true)],
            currentId: "c"
        )
        #expect(winner == "b")
    }

    @Test func aCurrentNodeThatIsNotPreferredIsLeftForAPreferredOne() {
        // the hysteresis that keeps a working current node does not hold one the chain does not prefer
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.1, height: 100, preferred: false), result("b", time: 0.15, height: 100, preferred: true)],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    @Test func withoutAPreferredNodeAnyWorkingOneIsSelected() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: 100, preferred: false), result("b", time: 0.2, height: 100, preferred: false)],
            currentId: "a"
        )
        #expect(winner == "b")
    }

    @Test func aLaggingPreferredNodeDoesNotCount() {
        let winner = NodeAutoSelector.fastestNodeId(
            results: [result("a", time: 0.5, height: 100, preferred: false), result("b", time: 0.1, height: 80, preferred: true)],
            currentId: "a"
        )
        #expect(winner == nil)
    }
}
