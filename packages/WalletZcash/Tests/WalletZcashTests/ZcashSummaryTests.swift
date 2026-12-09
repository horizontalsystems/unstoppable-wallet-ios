import Foundation
import Testing
@testable import WalletCore
@testable import WalletZcash

/// What `ZcashPlugin.summary(record:)` decides that no manual pass shows: which records carry a fee, that Zcash feeds
/// the spam cache nothing, the raw-transaction flag and the direction of a shielding move.
struct ZcashSummaryTests {
    private let plugin = ZcashPlugin()

    @Test func incomingCarriesNoFee() throws {
        let summary = try #require(plugin.summary(record: ZcashRecordLogicTests.incoming(fee: Decimal(string: "0.0001"))))

        #expect(summary.fee == nil)
    }

    @Test func outgoingCarriesItsFee() throws {
        let record = try ZcashRecordLogicTests.outgoing(failed: false, recipients: [ZcashRecordLogicTests.address(ZcashRecordLogicTests.transparent)])
        let summary = try #require(plugin.summary(record: record))

        #expect(summary.fee == record.fee)
        #expect(summary.fee != nil)
    }

    @Test func shieldingCarriesItsFee() throws {
        let record = ZcashRecordLogicTests.shielding(direction: .shield)
        let summary = try #require(plugin.summary(record: record))

        #expect(summary.fee == record.fee)
        #expect(summary.fee != nil)
    }

    @Test func noRecordFeedsTheSpamCache() throws {
        let records: [TransactionRecord] = try [
            ZcashRecordLogicTests.incoming(),
            ZcashRecordLogicTests.outgoing(failed: false, recipients: [ZcashRecordLogicTests.address(ZcashRecordLogicTests.transparent)]),
            ZcashRecordLogicTests.shielding(direction: .migrate),
        ]

        for record in records {
            let spamAddresses = try #require(plugin.summary(record: record)?.spamAddresses)

            #expect(spamAddresses.outgoing == nil)
            #expect(spamAddresses.counterparties.isEmpty)
        }
    }

    @Test func rawTransactionFlagMirrorsTheRecord() throws {
        for flag in [true, false] {
            let records: [TransactionRecord] = try [
                ZcashRecordLogicTests.incoming(showRawTransaction: flag),
                ZcashRecordLogicTests.outgoing(failed: false, recipients: [ZcashRecordLogicTests.address(ZcashRecordLogicTests.transparent)], showRawTransaction: flag),
                ZcashRecordLogicTests.shielding(direction: .unshield, showRawTransaction: flag),
            ]

            for record in records {
                #expect(try #require(plugin.summary(record: record)).showsRawTransaction == flag)
            }
        }
    }

    @Test func shieldingKeepsItsDirection() throws {
        for direction in [TransactionSummary.ShieldingDirection.shield, .unshield, .migrate] {
            let summary = try #require(plugin.summary(record: ZcashRecordLogicTests.shielding(direction: direction)))

            guard case let .shielding(_, summaryDirection, _) = summary.kind else {
                Issue.record("not a shielding summary")
                continue
            }

            #expect(summaryDirection == direction)
        }
    }

    @Test func wrapperDirectionMapsToShieldOrUnshield() {
        #expect(TransactionSummary.ShieldingDirection(direction: .shield) == .shield)
        #expect(TransactionSummary.ShieldingDirection(direction: .unshield) == .unshield)
    }
}
