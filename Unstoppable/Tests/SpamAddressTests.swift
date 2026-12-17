import EvmKit
import Foundation
import GRDB
import MarketKit
import RxSwift
import Testing
import TronKit
@testable import WalletCore

/// The address a spam transaction is remembered by, which Phishing Check finds. Fixtures follow
/// address poisoning seen on Ethereum: someone else's transaction moves a zero amount of a real token,
/// or some amount of a fake one, "from" the user to a look-alike of an address the user paid.
struct SpamAddressTests {
    // MARK: - Which address

    @Test func fakeOutgoingTransferGivesItsRecipient() {
        let zero = TransferEvents(outgoing: [event(Self.lookalike, Self.usdt, 0)])
        let fakeToken = TransferEvents(outgoing: [event(Self.lookalike, raw: 2)])

        #expect(SpamManager.spamAddress(events: zero) == Self.lookalike)
        #expect(SpamManager.spamAddress(events: fakeToken) == Self.lookalike)
    }

    @Test func receivedSpamGivesItsSender() {
        let dust = TransferEvents(incoming: [event(Self.sender, Self.usdt, 0.0001)])

        #expect(SpamManager.spamAddress(events: dust) == Self.sender)
    }

    /// As on Android, the transfer scored highest wins, incoming first on a tie: an unknown token
    /// outranks a zero token value
    @Test func strongerTransferWins() {
        let fakeOverZero = TransferEvents(
            incoming: [event(Self.sender, Self.usdt, 1)],
            outgoing: [event("0xzero", Self.usdt, 0), event(Self.lookalike, raw: 1)]
        )
        let receivedFakeOverSentZero = TransferEvents(
            incoming: [event(Self.sender, raw: 1)],
            outgoing: [event(Self.lookalike, Self.usdt, 0)]
        )
        let zeroNativeOverZeroToken = TransferEvents(
            outgoing: [event("0xzero", Self.usdt, 0), event(Self.lookalike, Self.eth, 0)]
        )

        #expect(SpamManager.spamAddress(events: fakeOverZero) == Self.lookalike)
        #expect(SpamManager.spamAddress(events: receivedFakeOverSentZero) == Self.sender)
        #expect(SpamManager.spamAddress(events: zeroNativeOverZeroToken) == Self.lookalike)
    }

    @Test func poisoningTransfers() {
        #expect(event(Self.lookalike, Self.usdt, 0).isPoisoning)
        #expect(event(Self.lookalike, raw: 1).isPoisoning)
        #expect(TransferEvent(address: Self.lookalike, value: AppValue(kind: .unknownToken(tokenName: "UಽDT", tokenCode: "UಽDT", tokenDecimals: 6), value: 2)).isPoisoning)
        #expect(!event(Self.lookalike, Self.usdt, -1).isPoisoning)
    }

    // MARK: - From a record to Phishing Check

    /// The issue's case: the scan marks a fake outgoing transfer as spam and saves its look-alike,
    /// which an address check finds however its letters are cased
    @Test func evmFakeOutgoingTransferIsFoundByAddress() throws {
        let (manager, storage) = try makeManager(blockchainType: .ethereum)
        let record = ExternalContractCallTransactionRecord(
            source: TransactionSource(blockchainType: .ethereum, meta: nil),
            transaction: EvmKit.Transaction(hash: Data([0x01]), timestamp: 1, isFailed: false),
            baseToken: Self.eth,
            incomingEvents: [],
            outgoingEvents: [event(Self.lookalike, Self.usdt, 0)],
            protected: false
        )

        manager.update(records: [record])

        #expect(record.spam)
        #expect(manager.isSpam(address: Self.lookalike.lowercased()))
        let scanned = try storage.findScanned(transactionHash: Data([0x01]))
        #expect(scanned?.spamAddress == Self.lookalike)
        #expect(!manager.isSpam(address: Self.original.lowercased()))
    }

    @Test func tronFakeOutgoingTransferIsFoundByAddress() throws {
        let (manager, _) = try makeManager(blockchainType: .tron)
        let lookalike = "TXk8rQSAvPvBBNtqSoY6nCfsXWCSSpTVQY"
        let record = TronExternalContractCallTransactionRecord(
            source: TransactionSource(blockchainType: .tron, meta: nil),
            transaction: TronKit.Transaction(hash: Data([0x02]), timestamp: 1, isFailed: false, blockNumber: 1, confirmed: true),
            baseToken: Self.trx,
            incomingEvents: [],
            outgoingEvents: [event(lookalike, raw: 10)]
        )

        manager.update(records: [record])

        #expect(record.spam)
        #expect(manager.isSpam(address: lookalike.lowercased()))
    }

    /// A contact clears the saved verdict, so the address check passes again
    @Test func contactClearsFoundAddress() throws {
        let (manager, storage) = try makeManager(blockchainType: .ethereum)
        let record = ExternalContractCallTransactionRecord(
            source: TransactionSource(blockchainType: .ethereum, meta: nil),
            transaction: EvmKit.Transaction(hash: Data([0x03]), timestamp: 1, isFailed: false),
            baseToken: Self.eth,
            incomingEvents: [],
            outgoingEvents: [event(Self.lookalike, Self.usdt, 0)],
            protected: false
        )
        manager.update(records: [record])

        try storage.markNotSpam(addresses: [Self.lookalike])

        #expect(!manager.isSpam(address: Self.lookalike.lowercased()))
    }

    // MARK: - Helpers

    private static let lookalike = "0x589528D69bB0804004ddaDd5b61750276787960c"
    private static let original = "0x589500874eDC8301447fF50915F04A9c207D960c"
    private static let sender = "0x1aa04Fed52fD07962C074DdFa46f73A5795e176c"

    private static let eth = Token(
        coin: Coin(uid: "ethereum", name: "Ethereum", code: "ETH"),
        blockchain: Blockchain(type: .ethereum, name: "Ethereum", explorerUrl: nil),
        type: .native,
        decimals: 18
    )

    private static let usdt = Token(
        coin: Coin(uid: "tether", name: "Tether", code: "USDT"),
        blockchain: Blockchain(type: .ethereum, name: "Ethereum", explorerUrl: nil),
        type: .eip20(address: "0xdac17f958d2ee523a2206206994597c13d831ec7"),
        decimals: 6
    )

    private static let trx = Token(
        coin: Coin(uid: "tron", name: "TRON", code: "TRX"),
        blockchain: Blockchain(type: .tron, name: "TRON", explorerUrl: nil),
        type: .native,
        decimals: 6
    )

    private func event(_ address: String, _ token: Token, _ value: Decimal) -> TransferEvent {
        TransferEvent(address: address, value: AppValue(token: token, value: value))
    }

    private func event(_ address: String, raw value: Decimal) -> TransferEvent {
        TransferEvent(address: address, value: AppValue(kind: .raw, value: value))
    }

    /// A manager with nothing to load at start, scoring by `OutgoingPoisoningFilter` alone
    private func makeManager(blockchainType: BlockchainType) throws -> (SpamManager, ScannedTransactionStorage) {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("spam-address-\(UUID().uuidString).sqlite").path
        let storage = try ScannedTransactionStorage(dbPool: DatabasePool(path: path))
        let manager = SpamManager(
            accountId: "spam-address-tests",
            blockchainType: blockchainType,
            storage: storage,
            filterChain: SpamFilterChain().append(OutgoingPoisoningFilter()),
            scoreEvaluator: SpamScoreEvaluator(),
            outputCache: OutputTransactionCache(storage: storage)
        )
        manager.initialize(adapter: EmptyTransactionsAdapter())

        return (manager, storage)
    }
}

private final class EmptyTransactionsAdapter: ITransactionsAdapter {
    var syncing: Bool {
        false
    }

    var syncingObservable: Observable<Void> {
        .empty()
    }

    var lastBlockInfo: LastBlockInfo? {
        nil
    }

    var lastBlockUpdatedObservable: Observable<Void> {
        .empty()
    }

    var explorerTitle: String {
        ""
    }

    var additionalTokenQueries: [TokenQuery] {
        []
    }

    func explorerUrl(transactionHash _: String) -> String? {
        nil
    }

    func transactionsObservable(token _: MarketKit.Token?, filter _: TransactionTypeFilter, address _: String?) -> Observable<[TransactionRecord]> {
        .empty()
    }

    func transactionsSingle(paginationData _: String?, token _: MarketKit.Token?, filter _: TransactionTypeFilter, address _: String?, limit _: Int) -> Single<[TransactionRecord]> {
        .just([])
    }

    func allTransactionsAfter(paginationData _: String?) -> Single<[TransactionRecord]> {
        .just([])
    }

    func rawTransaction(hash _: String) -> String? {
        nil
    }
}
