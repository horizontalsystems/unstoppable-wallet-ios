import Foundation
import MarketKit
import Testing
@testable import WalletCore
import ZODLSwiftWalletSDK

/// The logic of the Zcash transaction records that decides what the user can do with a transaction, which no screen
/// shows directly: whether a failed send offers Resend.
struct ZcashRecordLogicTests {
    private static let token = Token(
        coin: Coin(uid: "zcash", name: "Zcash", code: "ZEC"),
        blockchain: Blockchain(type: .zcash, name: "Zcash", explorerUrl: nil),
        type: .native,
        decimals: 8
    )

    private static let transparent = "t1RBzFrCTWSZe3FJbDewtveUMRX2og4kKph"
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

    private static func outgoing(
        failed: Bool, to: String? = transparent, recipients: [TransactionRecipient], isShielding: Bool = false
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
            lockInfo: nil,
            conflictingHash: nil,
            showRawTransaction: true,
            amount: Decimal(string: "0.5")!,
            to: to,
            sentToSelf: false,
            memo: "memo",
            replaceable: false,
            recipients: recipients,
            isShielding: isShielding
        )
    }

    private static func address(_ encoded: String) throws -> TransactionRecipient {
        try .address(Recipient(encoded, network: .mainnet))
    }

    /// The SDK's account id has no public initializer; its `Codable` form is the one public way to build one.
    private static func internalAccount() throws -> TransactionRecipient {
        let json = #"{"id": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]}"#
        return try .internalAccount(JSONDecoder().decode(AccountUUID.self, from: Data(json.utf8)))
    }
}
