/// The one way to a secret source, for the signer and the exporter. A source that needs the user is never asked by a
/// background read: the read is parked, and the next read the user starts for the account serves it with the same secret.
final class SecretReader: Sendable {
    private let source: any ISecretSource
    private let pendingRequestStore: PendingSecretRequestStore
    private let isBlocked: @Sendable () -> Bool

    /// `isBlocked`: whether no secret may be read now, because the accounts wait to be wiped.
    init(source: any ISecretSource, pendingRequestStore: PendingSecretRequestStore, isBlocked: @escaping @Sendable () -> Bool) {
        self.source = source
        self.pendingRequestStore = pendingRequestStore
        self.isBlocked = isBlocked
    }

    var requiresUserInteraction: Bool {
        source.requiresUserInteraction
    }

    /// `onServedLater` receives the value of `body` when the read was parked: its caller has already got
    /// `AccountSignerError.interactionRequired`.
    func withSecret<T: Sendable>(
        accountId: String,
        purpose: SecretPurpose,
        initiation: SecretInitiation,
        onServedLater: (@Sendable (T) throws -> Void)? = nil,
        _ body: @escaping @Sendable (borrowing AccountSecret) throws -> T
    ) async throws -> T {
        try Task.checkCancellation()

        guard !isBlocked() else {
            throw AccountSignerError.secretUnavailable
        }

        if initiation == .background, source.requiresUserInteraction {
            let request = PendingSecretRequest(purpose: purpose) { secret in
                let value = try body(secret)
                try onServedLater?(value)
            }
            pendingRequestStore.park(request, for: accountId)
            throw AccountSignerError.interactionRequired
        }

        var hasServed = false
        // after the source has let go of the secret, also when it throws
        defer {
            if hasServed {
                pendingRequestStore.notifyUpdated(accountId: accountId)
            }
        }

        return try await source.withSecret(accountId: accountId, purpose: purpose, initiation: initiation) { secret in
            // the source may have waited for the user, and the wait for the wipe may have begun meanwhile
            guard !isBlocked() else {
                throw AccountSignerError.secretUnavailable
            }
            try Task.checkCancellation()

            // also when `body` throws: the source has supplied the secret all the same
            defer {
                if initiation == .user {
                    hasServed = servePending(accountId: accountId, secret: secret)
                }
            }

            return try body(secret)
        }
    }

    /// A request that fails, or that the wait for the wipe stops, waits for the next read; it does not fail the one the user
    /// started. Returns whether there were any.
    private func servePending(accountId: String, secret: borrowing AccountSecret) -> Bool {
        let drain = pendingRequestStore.drain(for: accountId)
        var failed = [PendingSecretRequestStore.ParkedRequest]()

        for parked in drain.requests {
            // the account may have been removed since the drain; a removal during `serve` stops only the requests after it
            guard pendingRequestStore.isActive(drain) else {
                break
            }

            guard !isBlocked() else {
                failed.append(parked)
                continue
            }

            do {
                try parked.request.serve(secret)
            } catch {
                failed.append(parked)
            }
        }

        pendingRequestStore.finish(drain, restoring: failed)

        return !drain.requests.isEmpty
    }
}
