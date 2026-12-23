import Combine
import Foundation
import ReownWalletKit
import Testing
@testable import WalletCore

@Suite(.timeLimit(.minutes(1)))
struct WCPairingServiceTests {
    private let client = WCSpySignClient()

    private func uri(version: String = "2", expiry: UInt64 = UInt64(Date().timeIntervalSince1970) + 300) -> String {
        "wc:\(WCTestFixtures.topic)@\(version)?relay-protocol=irn&symKey=\(String(repeating: "ab", count: 32))&expiryTimestamp=\(expiry)"
    }

    @Test func invalidUriIsRejectedWithoutPairing() async {
        let service = WCPairingService(signClient: client, proposalTimeout: 0.2)
        await #expect(throws: WCPairingService.PairingError.invalidUri) {
            try await service.pair(uri: "not a wallet connect uri")
        }
        #expect(client.pairedUris.isEmpty)
    }

    @Test func expiredUriIsReportedSeparately() async {
        let service = WCPairingService(signClient: client, proposalTimeout: 0.2)
        await #expect(throws: WCPairingService.PairingError.expiredUri) {
            try await service.pair(uri: uri(expiry: 1))
        }
        #expect(client.pairedUris.isEmpty)
    }

    @Test func version1IsUnsupported() async {
        let service = WCPairingService(signClient: client, proposalTimeout: 0.2)
        await #expect(throws: WCPairingService.PairingError.unsupportedVersion) {
            try await service.pair(uri: uri(version: "1"))
        }
    }

    @Test func proposalArrivingInTimeCompletesPairing() async throws {
        let service = WCPairingService(signClient: client, proposalTimeout: 10)
        nonisolated(unsafe) let proposal = try WCPairingFixtures.proposal()
        // sent after `pair` has read its proposal counter, so it counts as new
        client.onPair = { [client] in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
                client.sessionProposalSubject.send((proposal: proposal, context: nil))
            }
        }

        try await service.pair(uri: uri())

        #expect(client.pairedUris.count == 1)
        #expect(client.pairedUris[0].topic == WCTestFixtures.topic)
    }

    @Test func proposalDeliveredDuringPairIsNotMissed() async throws {
        // a short timeout only matters when no proposal comes; under a loaded parallel run 0.2 s can expire first
        let service = WCPairingService(signClient: client, proposalTimeout: 10)
        let proposal = try WCPairingFixtures.proposal()
        client.onPair = { [client] in client.sessionProposalSubject.send((proposal: proposal, context: nil)) }

        try await service.pair(uri: uri())

        #expect(client.pairedUris.count == 1)
    }

    @Test func missingProposalTimesOut() async throws {
        let service = WCPairingService(signClient: client, proposalTimeout: 0.2)
        await #expect(throws: WCPairingService.PairingError.proposalTimeout) {
            try await service.pair(uri: uri())
        }
        // the SDK's pair() runs in its own task, which can start after the timeout on a loaded machine
        try await wcWaitUntil { client.pairedUris.count == 1 }
    }

    @Test func relayFailurePropagates() async {
        client.pairError = RelayDown()
        let service = WCPairingService(signClient: client, proposalTimeout: 10)
        await #expect(throws: RelayDown.self) {
            try await service.pair(uri: uri())
        }
    }
}

private struct RelayDown: Error {}
