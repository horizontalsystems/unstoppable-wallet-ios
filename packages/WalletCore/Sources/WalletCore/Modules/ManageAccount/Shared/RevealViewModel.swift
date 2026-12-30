import Combine

/// A screen that shows a key or a phrase. It reads the value when it opens, holds it only while it is alive, and can read it
/// again after a failure.
@MainActor
open class RevealViewModel<Value: Sendable>: ObservableObject {
    /// `nil` while it is being read and after a failure.
    @Published public private(set) var value: Value?
    @Published public private(set) var failed = false

    private let read: @MainActor () async throws -> Value?
    private var task: Task<Void, Never>?

    /// `read` returns `nil` when the account has no such value, which the screen shows as a failure.
    public init(read: @escaping @MainActor () async throws -> Value?) {
        self.read = read

        load()
    }

    deinit {
        task?.cancel()
    }

    /// Drops the value and reads it again; the result of a read that is still running is ignored.
    public func load() {
        task?.cancel()
        value = nil
        failed = false

        task = Task { [weak self, read] in
            let result: Result<Value?, Error>

            do {
                result = try await .success(read())
            } catch {
                result = .failure(error)
            }

            self?.finish(result: result)
        }
    }

    /// For a tap on the card while there is no value: reads it again after a failure, does nothing while it is being read.
    public func retryIfFailed() {
        if failed {
            load()
        }
    }

    /// The hint of the hidden card: `defaultHint`, or to try again after a failure.
    public func cardHint(default defaultHint: String) -> String {
        failed ? "button.try_again".localized : defaultHint
    }

    private func finish(result: Result<Value?, Error>) {
        guard !Task.isCancelled else {
            return
        }

        switch result {
        case let .success(value?):
            self.value = value
        case .success(nil):
            fail()
        case let .failure(error):
            fail(silently: error.isSecretReadCancellation)
        }
    }

    private func fail(silently: Bool = false) {
        failed = true

        if !silently {
            HudHelper.instance.show(banner: .error(string: "alert.error".localized))
        }
    }
}
