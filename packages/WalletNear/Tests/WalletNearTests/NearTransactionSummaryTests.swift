import Foundation
import MarketKit
import Testing
@testable import WalletCore
@testable import WalletNear

/// The NEAR half of the spam dispatch: a signed send record becomes a `.send` summary with its recipient
struct NearTransactionSummaryTests {
    @Test func signedSendRecordGivesASendSummaryWithItsRecipient() throws {
        let token = Token(
            coin: Coin(uid: "near", name: "NEAR Protocol", code: "NEAR"),
            blockchain: Blockchain(type: .near, name: "NEAR", explorerUrl: nil),
            type: .native,
            decimals: 24
        )
        let record = NearTransactionRecord(
            source: TransactionSource(blockchainType: .near, meta: nil),
            hash: "hash",
            blockHeight: 1,
            timestamp: 1,
            pending: false,
            failed: false,
            expired: false,
            signed: true,
            type: .send(value: AppValue(token: token, value: 1), to: "recipient.near", sentToSelf: false, memo: nil),
            fee: nil
        )

        let summary = try #require(NearPlugin(fastNearApiKey: nil).summary(record: record))

        guard case let .send(_, to, _, _) = summary.kind else {
            Issue.record("expected a send, got \(summary.kind)")
            return
        }
        #expect(to == "recipient.near")
        #expect(summary.signedByAccount)
    }
}
