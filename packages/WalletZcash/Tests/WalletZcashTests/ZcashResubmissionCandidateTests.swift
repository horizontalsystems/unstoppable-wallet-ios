import Testing
@testable import WalletZcash

/// Moved out of the app's `BackgroundTaskManagerTests`: which sent transactions the background resubmission picks up.
struct ZcashResubmissionCandidateTests {
    @Test func pendingSentTransactionIsCandidate() {
        let candidate = ZcashAdapter.isResubmissionCandidate(isSentTransaction: true, minedHeight: nil, hasRaw: true, expiryHeight: 1100, latestHeight: 1000)
        #expect(candidate)
    }

    @Test func minedTransactionIsNotCandidate() {
        let candidate = ZcashAdapter.isResubmissionCandidate(isSentTransaction: true, minedHeight: 900, hasRaw: true, expiryHeight: 1100, latestHeight: 1000)
        #expect(!candidate)
    }

    @Test func receivedTransactionIsNotCandidate() {
        let candidate = ZcashAdapter.isResubmissionCandidate(isSentTransaction: false, minedHeight: nil, hasRaw: true, expiryHeight: 1100, latestHeight: 1000)
        #expect(!candidate)
    }

    @Test func expiredTransactionIsNotCandidate() {
        let candidate = ZcashAdapter.isResubmissionCandidate(isSentTransaction: true, minedHeight: nil, hasRaw: true, expiryHeight: 1000, latestHeight: 1000)
        #expect(!candidate)
    }

    @Test func missingRawIsNotCandidate() {
        let candidate = ZcashAdapter.isResubmissionCandidate(isSentTransaction: true, minedHeight: nil, hasRaw: false, expiryHeight: 1100, latestHeight: 1000)
        #expect(!candidate)
    }

    @Test func noExpiryIsNotCandidate() {
        let nilExpiry = ZcashAdapter.isResubmissionCandidate(isSentTransaction: true, minedHeight: nil, hasRaw: true, expiryHeight: nil, latestHeight: 1000)
        let zeroExpiry = ZcashAdapter.isResubmissionCandidate(isSentTransaction: true, minedHeight: nil, hasRaw: true, expiryHeight: 0, latestHeight: 1000)
        #expect(!nilExpiry)
        #expect(!zeroExpiry)
    }
}
