import Combine
import Testing
@testable import WalletCore

@MainActor
struct BackgroundTaskManagerTests {
    @Test func criticalSectionActivatesAndCompletes() async throws {
        let manager = BackgroundTaskManager()
        #expect(!manager.isCriticalActive)

        try await manager.performCritical(name: "test") {
            #expect(manager.isCriticalActive)
        }

        #expect(!manager.isCriticalActive)
    }

    @Test func nestedSectionsStayActiveUntilLastEnds() async throws {
        let manager = BackgroundTaskManager()

        try await manager.performCritical(name: "outer") {
            try await manager.performCritical(name: "inner") {
                #expect(manager.isCriticalActive)
            }
            #expect(manager.isCriticalActive) // inner ended, outer still holds
        }

        #expect(!manager.isCriticalActive)
    }

    @Test func completedPublisherFiresOnceAfterLastSection() async throws {
        let manager = BackgroundTaskManager()
        var completions = 0
        let cancellable = manager.criticalCompletedPublisher.sink { completions += 1 }

        try await manager.performCritical(name: "outer") {
            try await manager.performCritical(name: "inner") {}
        }

        #expect(completions == 1)
        cancellable.cancel()
    }

    @Test func throwingOperationStillEndsSection() async throws {
        struct TestError: Error {}
        let manager = BackgroundTaskManager()

        do {
            try await manager.performCritical(name: "failing") {
                throw TestError()
            }
            Issue.record("expected throw")
        } catch {}

        #expect(!manager.isCriticalActive)
    }

    @Test func operationResultIsReturned() async throws {
        let manager = BackgroundTaskManager()

        let value = try await manager.performCritical(name: "value") { 42 }
        #expect(value == 42)
    }
}
