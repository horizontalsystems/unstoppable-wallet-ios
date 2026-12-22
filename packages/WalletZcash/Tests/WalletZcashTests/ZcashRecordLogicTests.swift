import Foundation
import MarketKit
import Testing
@testable import WalletCore
@testable import WalletZcash
import ZODLSwiftWalletSDK

/// The logic of the Zcash transaction records that decides what the user can do with a transaction, which no screen
/// shows directly: whether a failed send offers Resend, and which records a type filter of the list shows.
struct ZcashRecordLogicTests {
    private static let token = Token(
        coin: Coin(uid: "zcash", name: "Zcash", code: "ZEC"),
        blockchain: Blockchain(type: .zcash, name: "Zcash", explorerUrl: nil),
        type: .native,
        decimals: 8
    )

    static let transparent = "t1RBzFrCTWSZe3FJbDewtveUMRX2og4kKph"
    private static let unified = "u1pg2aaph7jp8rpf6yhsza25722sg5fcn3vaca6ze27hqjw7jvvhhuxkpcg0ge9xh6drsgdkda8qjq5chpehkcpxf87rnjryjqwymdheptpvnljqqrjqzjwkc2ma6hcq666kgwfytxwac8eyex6ndgr6ezte66706e3vaqrd25dzvzkc69kw0jgywtd0cmq52q5lkw6uh7hyvzjse8ksx"

    @Test func failedSendToOneAddressIsResendable() throws {
        let record = try Self.outgoing(failed: true, recipients: [Self.address(Self.transparent), Self.internalAccount()])

        #expect(record.isResendable)
    }

    @Test func sendThatDidNotFailIsNotResendable() throws {
        let record = try Self.outgoing(failed: false, recipients: [Self.address(Self.transparent)])

        #expect(!record.isResendable)
    }

    @Test func shieldingIsNotResendable() throws {
        let record = try Self.outgoing(failed: true, recipients: [Self.address(Self.transparent)], isShielding: true)

        #expect(!record.isResendable)
    }

    @Test func sendWithoutRecipientAddressIsNotResendable() throws {
        let record = try Self.outgoing(failed: true, to: nil, recipients: [Self.address(Self.transparent)])

        #expect(!record.isResendable)
    }

    @Test func sendToTwoAddressesIsNotResendable() throws {
        let record = try Self.outgoing(failed: true, recipients: [Self.address(Self.transparent), Self.address(Self.unified)])

        #expect(!record.isResendable)
    }

    @Test func sendToInternalAccountsOnlyIsNotResendable() throws {
        let record = try Self.outgoing(failed: true, recipients: [Self.internalAccount()])

        #expect(!record.isResendable)
    }

    @Test func incomingRecordMatchesIncomingAndAll() {
        let record = Self.incoming()

        #expect(ZcashAdapter.matches(record: record, filter: .all))
        #expect(ZcashAdapter.matches(record: record, filter: .incoming))
        #expect(!ZcashAdapter.matches(record: record, filter: .outgoing))
    }

    @Test func outgoingRecordMatchesOutgoingAndAll() throws {
        let record = try Self.outgoing(failed: false, recipients: [Self.address(Self.transparent)])

        #expect(ZcashAdapter.matches(record: record, filter: .all))
        #expect(ZcashAdapter.matches(record: record, filter: .outgoing))
        #expect(!ZcashAdapter.matches(record: record, filter: .incoming))
    }

    @Test func shieldingAndMigrationRecordsMatchAllOnly() {
        for direction in [TransactionSummary.ShieldingDirection.shield, .unshield, .migrate] {
            let record = Self.shielding(direction: direction)

            #expect(ZcashAdapter.matches(record: record, filter: .all))
            #expect(!ZcashAdapter.matches(record: record, filter: .incoming))
            #expect(!ZcashAdapter.matches(record: record, filter: .outgoing))
        }
    }

    static func incoming(fee: Decimal? = Decimal(string: "0.0001"), showRawTransaction: Bool = false, memo: String? = nil) -> ZcashIncomingTransactionRecord {
        ZcashIncomingTransactionRecord(
            token: token,
            source: TransactionSource(blockchainType: .zcash, meta: nil),
            uid: "hash",
            transactionHash: "hash",
            transactionIndex: 0,
            blockHeight: 100,
            confirmationsThreshold: 10,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            fee: fee,
            failed: false,
            showRawTransaction: showRawTransaction,
            amount: Decimal(string: "0.5")!,
            from: transparent,
            to: nil,
            memo: memo
        )
    }

    static func shielding(direction: TransactionSummary.ShieldingDirection, showRawTransaction: Bool = false) -> ZcashShieldingTransactionRecord {
        ZcashShieldingTransactionRecord(
            token: token,
            source: TransactionSource(blockchainType: .zcash, meta: nil),
            uid: "hash",
            transactionHash: "hash",
            transactionIndex: 0,
            blockHeight: 100,
            confirmationsThreshold: 10,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            fee: Decimal(string: "0.0001"),
            failed: false,
            showRawTransaction: showRawTransaction,
            amount: Decimal(string: "0.5")!,
            direction: direction,
            memo: nil
        )
    }

    static func outgoing(
        failed: Bool, to: String? = transparent, recipients: [TransactionRecipient], isShielding: Bool = false, showRawTransaction: Bool = true
    ) throws -> ZcashOutgoingTransactionRecord {
        ZcashOutgoingTransactionRecord(
            token: token,
            source: TransactionSource(blockchainType: .zcash, meta: nil),
            uid: "hash",
            transactionHash: "hash",
            transactionIndex: 0,
            blockHeight: nil,
            confirmationsThreshold: 10,
            date: Date(timeIntervalSince1970: 1_700_000_000),
            fee: Decimal(string: "0.0001"),
            failed: failed,
            showRawTransaction: showRawTransaction,
            amount: Decimal(string: "0.5")!,
            to: to,
            memo: "memo",
            recipients: recipients,
            isShielding: isShielding
        )
    }

    // The pure rule: only the encoded form of the own address matters, so any address stands in for it.

    @Test func ownPostQuantumChangeIsNotThePayee() throws {
        let recipients = try [Self.address(Self.transparent), Self.address(Self.unified)]
        let paid = ZcashQuantumSafe.paidRecipients(recipients, ownAddress: Self.transparent, isSent: true)
        #expect(paid.compactMap(\.address) == [Self.unified])
    }

    @Test func aMoveToTheOwnPostQuantumAddressKeepsItsRecipient() throws {
        let recipients = try [Self.address(Self.transparent), Self.internalAccount()]
        let paid = ZcashQuantumSafe.paidRecipients(recipients, ownAddress: Self.transparent, isSent: true)
        #expect(paid.count == 2)
    }

    @Test func aReceivedTransactionKeepsTheOwnPostQuantumAddress() throws {
        let recipients = try [Self.address(Self.transparent), Self.address(Self.unified)]
        let paid = ZcashQuantumSafe.paidRecipients(recipients, ownAddress: Self.transparent, isSent: false)
        #expect(paid.count == 2)
    }

    @Test func recipientsAreUnchangedWithoutAnOwnPostQuantumAddress() throws {
        let recipients = try [Self.address(Self.transparent), Self.address(Self.unified)]
        #expect(ZcashQuantumSafe.paidRecipients(recipients, ownAddress: nil, isSent: true).count == 2)
    }

    @Test func aTransferToTheOwnPostQuantumAddressReadsAsAMove() throws {
        let outputs = try [(recipient: Self.address(Self.transparent), value: Zatoshi(45_000_000)), (recipient: Self.internalAccount(), value: Zatoshi(4_911_000))]
        let selfTransfer = ZcashQuantumSafe.selfTransferValue(outputs, ownAddress: Self.transparent, isSent: true)
        #expect(selfTransfer == Zatoshi(45_000_000))
        #expect(ZcashTransactionWrapper.quantumSafeMove(sdkMove: nil, selfTransfer: selfTransfer, value: Zatoshi(-13000), fee: Zatoshi(13000)) == Zatoshi(45_000_000))
    }

    @Test func aPaymentToAnotherAddressIsNotASelfTransfer() throws {
        let outputs = try [(recipient: Self.address(Self.transparent), value: Zatoshi(1000)), (recipient: Self.address(Self.unified), value: Zatoshi(2000))]
        #expect(ZcashQuantumSafe.selfTransferValue(outputs, ownAddress: Self.transparent, isSent: true) == nil)
        #expect(ZcashQuantumSafe.selfTransferValue(outputs, ownAddress: Self.transparent, isSent: false) == nil)
        #expect(ZcashQuantumSafe.selfTransferValue([], ownAddress: Self.transparent, isSent: true) == nil)
    }

    @Test func aSelfTransferThatCostMoreThanItsFeeIsNotAMove() {
        #expect(ZcashTransactionWrapper.quantumSafeMove(sdkMove: nil, selfTransfer: Zatoshi(5000), value: Zatoshi(-20000), fee: Zatoshi(13000)) == nil)
        #expect(ZcashTransactionWrapper.quantumSafeMove(sdkMove: Zatoshi(7), selfTransfer: nil, value: Zatoshi(-1), fee: Zatoshi(1)) == Zatoshi(7))
    }

    static func address(_ encoded: String) throws -> TransactionRecipient {
        try .address(Recipient(encoded, network: .mainnet))
    }

    /// The SDK's account id has no public initializer; its `Codable` form is the one public way to build one.
    private static func internalAccount() throws -> TransactionRecipient {
        let json = #"{"id": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]}"#
        return try .internalAccount(JSONDecoder().decode(AccountUUID.self, from: Data(json.utf8)))
    }
}
