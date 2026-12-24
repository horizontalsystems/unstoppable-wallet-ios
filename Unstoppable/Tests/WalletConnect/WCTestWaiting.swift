import Foundation
import Testing

/// Polls until the condition holds; the timeout only matters when it never does
func wcWaitUntil(timeout: TimeInterval = 10, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition(), Date() < deadline {
        try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(condition(), sourceLocation: sourceLocation)
}

/// Returns once every block enqueued on the main queue before the call has run
@MainActor func wcSettleMain() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
}
