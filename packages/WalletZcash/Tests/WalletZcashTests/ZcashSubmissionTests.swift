import Foundation
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

struct ZcashSubmissionTests {
    private let txA = Data([1, 2, 3])
    private let txB = Data([4, 5, 6])
    private let endpoint = LightWalletEndpoint(address: "a", port: 443)

    @Test func allAcceptedIsFullSuccess() {
        let result = ZcashSendService.submitOutcomes([(txA, .accepted(by: endpoint)), (txB, .accepted(by: endpoint))])
        #expect(result.successCount == 2)
        #expect(result.submitFailure == nil)
    }

    @Test func rejectionIsSubmitFailureButLaterTxStillReported() {
        let result = ZcashSendService.submitOutcomes([(txA, .rejected(code: -26, message: "bad-orchard-bundle-authorization")), (txB, .accepted(by: endpoint))])
        #expect(result.successCount == 1)
        #expect(result.submitFailure != nil)
        #expect(result.txIds.count == 2)
    }

    @Test func transientRejectionStaysPending() {
        for message in ["duplicate-nullifier", "inputs-spent", "txn-already-in-mempool", "something unknown"] {
            let result = ZcashSendService.submitOutcomes([(txA, .rejected(code: -25, message: message))])
            #expect(result.submitFailure == nil, "\(message)")
            #expect(result.resubmitable == true, "\(message)")
            #expect(result.txIds.count == 1)
        }
    }

    @Test func localRefusalIsSyncRequired() {
        let result = ZcashSendService.submitOutcomes([(txA, .rejected(code: TransactionSubmissionRefusal.wrongConsensusBranch.code, message: "wrong branch"))])
        guard (result.submitFailure as? ZcashAppError)?.reason == .syncRequired else {
            Issue.record("expected syncRequired, got \(String(describing: result.submitFailure))")
            return
        }
    }

    @Test func nodeRejectionKeepsNodeError() {
        let result = ZcashSendService.submitOutcomes([(txA, .rejected(code: -25, message: "bad-txns-sapling-bundle-invalid"))])
        guard case .invalidResponse = result.submitFailure as? AppError else {
            Issue.record("expected invalidResponse, got \(String(describing: result.submitFailure))")
            return
        }
    }

    @Test func unreachableIsResubmitableGrpcFailure() {
        let result = ZcashSendService.submitOutcomes([(txA, .unreachable)])
        #expect(result.successCount == 0)
        #expect(result.submitFailure == nil)
        #expect(result.resubmitable == true)
    }

    @Test func everyCreatedTransactionIsSubmittedEvenAfterRejection() async {
        let broadcaster = MockZcashBroadcaster(outcomes: [.rejected(code: -25, message: "dup"), .accepted(by: endpoint)])
        let created = [CreatedTransaction(txId: txA, raw: Data(), expiryHeight: nil), CreatedTransaction(txId: txB, raw: Data(), expiryHeight: nil)]
        _ = await ZcashSendService.submit(created: created, via: broadcaster, endpoint: endpoint)
        #expect(broadcaster.submitted == [txA, txB])
    }

    // MARK: - creating without the seed (SDK 9.0.0)

    private func spendingKey() throws -> UnifiedSpendingKey {
        try DerivationTool(networkType: .mainnet).deriveUnifiedSpendingKey(seed: [UInt8](repeating: 7, count: 64), accountIndex: .zero)
    }

    @Test func aProposalThatNeedsPostQuantumCoinsReadsAsInsufficientFunds() async throws {
        // the SDK refuses it without the seed, before anything is stored: the shielded funds do not cover the payment
        let broadcaster = RefusingZcashBroadcaster(error: ZODLSwiftWalletSDK.ZcashError.rustCreateToAddressQuantumSafeSeedRequired)
        do {
            _ = try await ZcashSendService.create(proposal: .testOnlyFakeProposal(totalFee: 10000), spendingKey: spendingKey(), via: broadcaster)
            Issue.record("created")
        } catch {
            guard case .insufficientFunds? = error as? ZcashWalletError else {
                Issue.record("got \(error)")
                return
            }
        }
        #expect(broadcaster.seedlessCalls == 1)
    }

    @Test func anyOtherCreationErrorStaysWhatItIs() async throws {
        let failure = ZODLSwiftWalletSDK.ZcashError.rustProposalScanRequired
        let broadcaster = RefusingZcashBroadcaster(error: failure)
        do {
            _ = try await ZcashSendService.create(proposal: .testOnlyFakeProposal(totalFee: 10000), spendingKey: spendingKey(), via: broadcaster)
            Issue.record("created")
        } catch {
            #expect(error as? ZODLSwiftWalletSDK.ZcashError == failure)
        }
    }

    @Test func aProposalThatNeedsPostQuantumCoinsIsCreatedWithTheSeedOnceTheUserWasWarned() async throws {
        let broadcaster = RefusingZcashBroadcaster(error: ZODLSwiftWalletSDK.ZcashError.rustCreateToAddressQuantumSafeSeedRequired)
        let created = try await ZcashSendService.create(
            proposal: .testOnlyFakeProposalSpendingTransparent(totalFee: 10000), spendingKey: spendingKey(),
            quantumSafeSeed: [UInt8](repeating: 7, count: 64), via: broadcaster
        )
        #expect(created.isEmpty)
        #expect(broadcaster.seedlessCalls == 1)
        #expect(broadcaster.seedCalls == 1)
    }

    @Test func theSeedIsNotUsedWhenTheSeedlessCreationSucceeds() async throws {
        let broadcaster = RefusingZcashBroadcaster(error: nil)
        _ = try await ZcashSendService.create(
            proposal: .testOnlyFakeProposal(totalFee: 10000), spendingKey: spendingKey(),
            quantumSafeSeed: [UInt8](repeating: 7, count: 64), via: broadcaster
        )
        #expect(broadcaster.seedCalls == 0)
    }

    @Test func theSeedIsNotUsedForAnyOtherCreationError() async throws {
        let broadcaster = RefusingZcashBroadcaster(error: ZODLSwiftWalletSDK.ZcashError.rustProposalScanRequired)
        do {
            _ = try await ZcashSendService.create(
                proposal: .testOnlyFakeProposal(totalFee: 10000), spendingKey: spendingKey(),
                quantumSafeSeed: [UInt8](repeating: 7, count: 64), via: broadcaster
            )
            Issue.record("created")
        } catch {
            #expect(broadcaster.seedCalls == 0)
        }
    }

    @Test func onlyAProposalWithATransparentInputSpendsPublicFunds() {
        #expect(Proposal.testOnlyFakeProposalSpendingTransparent(totalFee: 10000).spendsTransparentFunds)
        #expect(!Proposal.testOnlyFakeProposal(totalFee: 10000).spendsTransparentFunds)
        #expect(!Proposal.testOnlyFakeProposal(totalFee: 10000, spendsLegacyOrchardFunds: true).spendsTransparentFunds)
    }

    @Test func thePublicFundsCautionIsAWarningNotAnError() {
        #expect(ZcashSendHelper.publicFundsCaution.type == .warning)
        #expect(ZcashSendHelper.publicFundsCaution.title?.isEmpty == false)
    }

    @Test func aProposalThatNeedsNoSeedIsCreatedInOneSeedlessCall() async throws {
        let broadcaster = RefusingZcashBroadcaster(error: nil)
        let created = try await ZcashSendService.create(proposal: .testOnlyFakeProposal(totalFee: 10000), spendingKey: spendingKey(), via: broadcaster)
        #expect(created.isEmpty)
        #expect(broadcaster.seedlessCalls == 1)
    }
}

/// Creates nothing: throws the given error from the seedless creation, or returns no transactions.
final class RefusingZcashBroadcaster: Broadcaster {
    private let error: Error?
    private(set) var seedlessCalls = 0
    private(set) var seedCalls = 0

    init(error: Error?) {
        self.error = error
    }

    func createProposedTransactions(proposal _: Proposal, spendingKey _: UnifiedSpendingKey) async throws -> [CreatedTransaction] {
        seedlessCalls += 1
        if let error {
            throw error
        }
        return []
    }

    func createProposedTransactions(
        proposal _: Proposal, spendingKey _: UnifiedSpendingKey, ovkPolicy _: OvkPolicy, sizeBound _: TransactionSizeBound, seed _: WalletSeed
    ) async throws -> [CreatedTransaction] {
        seedCalls += 1
        return []
    }

    func createTransactionFromPCZT(pcztWithProofs _: Pczt, pcztWithSigs _: Pczt) async throws -> [CreatedTransaction] {
        []
    }

    func submit(transaction _: CreatedTransaction, to _: [LightWalletEndpoint], timing _: SubmissionTiming) async -> TransactionSubmissionOutcome {
        .unreachable
    }

    func submit(transactions _: [CreatedTransaction], to _: [LightWalletEndpoint], timing _: SubmissionTiming) async -> [TransactionSubmissionReport] {
        []
    }

    func releaseForResubmission(transactions _: [CreatedTransaction], to _: [LightWalletEndpoint]) async {}
}

final class MockZcashBroadcaster: Broadcaster {
    private var outcomes: [TransactionSubmissionOutcome]
    private(set) var submitted: [Data] = []
    private(set) var released: [Data] = []

    init(outcomes: [TransactionSubmissionOutcome]) {
        self.outcomes = outcomes
    }

    func createProposedTransactions(proposal _: Proposal, spendingKey _: UnifiedSpendingKey) async throws -> [CreatedTransaction] {
        []
    }

    func createTransactionFromPCZT(pcztWithProofs _: Pczt, pcztWithSigs _: Pczt) async throws -> [CreatedTransaction] {
        []
    }

    func submit(transaction: CreatedTransaction, to _: [LightWalletEndpoint], timing _: SubmissionTiming) async -> TransactionSubmissionOutcome {
        submitted.append(transaction.txId)
        return outcomes.isEmpty ? .unreachable : outcomes.removeFirst()
    }

    func submit(transactions: [CreatedTransaction], to endpoints: [LightWalletEndpoint], timing: SubmissionTiming) async -> [TransactionSubmissionReport] {
        var reports: [TransactionSubmissionReport] = []
        for transaction in transactions {
            await reports.append(.init(txId: transaction.txId, outcome: submit(transaction: transaction, to: endpoints, timing: timing)))
        }
        return reports
    }

    func releaseForResubmission(transactions: [CreatedTransaction], to _: [LightWalletEndpoint]) async {
        released.append(contentsOf: transactions.map(\.txId))
    }
}
