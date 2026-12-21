import Foundation
import Testing
@testable import WalletCore

@MainActor
struct DevicePasscodeInvalidationTests {
    private final class Marker: InvalidationMarker {
        var recorded = false
        var failRead = false
        var failWrite = false
        var failRemove = false

        func exists() throws -> Bool {
            if failRead {
                throw CocoaError(.fileReadNoPermission)
            }
            return recorded
        }

        func record() throws {
            if failWrite {
                throw CocoaError(.fileWriteNoPermission)
            }
            recorded = true
        }

        func remove() throws {
            if failRemove {
                throw CocoaError(.fileWriteNoPermission)
            }
            recorded = false
        }
    }

    @Test func unreadableMarkerBlocksWithoutDeleting() {
        let marker = Marker()
        marker.failRead = true
        let gate = DevicePasscodeInvalidation(marker: marker)
        #expect(gate.pending)
        #expect(gate.begin(passcodeMissing: false) == .suspend)
        #expect(gate.finish { Issue.record("Unauthorized clear") } == .blocked)
        marker.failRead = false
        #expect(gate.begin(passcodeMissing: false, activation: true) == .ready)
        #expect(!gate.pending)
    }

    @Test func interruptedCleanupSurvivesPreferenceReset() throws {
        let suite = "invalidation-tests-" + UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(true, forKey: "pending_device_passcode_invalidation")
        let marker = Marker()
        let gate = DevicePasscodeInvalidation(marker: marker)
        #expect(gate.begin(passcodeMissing: false) == .ready)
        #expect(gate.begin(passcodeMissing: true) == .clear)
        #expect(marker.recorded)
        preferences.removePersistentDomain(forName: suite)
        let restarted = DevicePasscodeInvalidation(marker: marker)
        #expect(restarted.pending)
        #expect(restarted.begin(passcodeMissing: false) == .clear)
        var calls = 0
        #expect(restarted.finish { calls += 1 } == .recovered)
        #expect(calls == 1)
        #expect(!marker.recorded)
        #expect(!restarted.pending)
        #expect(restarted.begin(passcodeMissing: false) == .ready)
    }

    @Test func failedWriteRetriesOnlyOnceAfterActivationDuringDrain() {
        let marker = Marker()
        let gate = DevicePasscodeInvalidation(marker: marker)
        marker.failWrite = true
        #expect(gate.begin(passcodeMissing: true) == .suspend)
        #expect(gate.pending)
        #expect(gate.begin(passcodeMissing: false, activation: true) == .busy)
        #expect(gate.finish { Issue.record("Unrecorded clear") } == .retry)
        #expect(gate.begin(passcodeMissing: false, activation: true) == .suspend)
        #expect(gate.begin(passcodeMissing: false, activation: true) == .busy)
        #expect(gate.finish { Issue.record("Unrecorded retry") } == .blocked)
        marker.failWrite = false
        #expect(gate.begin(passcodeMissing: false) == .clear)
        #expect(gate.finish {} == .recovered)
    }

    @Test func staleCacheCannotRecreateRemovedMarker() {
        let marker = Marker()
        marker.recorded = true
        let gate = DevicePasscodeInvalidation(marker: marker)
        marker.recorded = false
        #expect(gate.begin(passcodeMissing: false) == .ready)
        #expect(!marker.recorded)
    }

    @Test func failedStoresOrRemovalKeepWritesClosed() {
        let marker = Marker()
        let gate = DevicePasscodeInvalidation(marker: marker)
        #expect(gate.begin(passcodeMissing: true) == .clear)
        #expect(gate.begin(passcodeMissing: false, activation: true) == .busy)
        #expect(gate.finish { throw CocoaError(.fileWriteUnknown) } == .retry)
        #expect(marker.recorded && gate.pending)
        marker.failRemove = true
        #expect(gate.begin(passcodeMissing: false, activation: true) == .clear)
        #expect(gate.finish {} == .blocked)
        #expect(marker.recorded && gate.pending)
        marker.failRemove = false
        #expect(gate.begin(passcodeMissing: false) == .clear)
        #expect(gate.begin(passcodeMissing: false) == .busy)
        #expect(gate.finish {} == .recovered)
        #expect(!gate.pending)
    }
}
