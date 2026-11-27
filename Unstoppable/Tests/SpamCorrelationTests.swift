import EvmKit
import Foundation
import GRDB
import MarketKit
import Testing
@testable import WalletCore

/// Android-parity fixtures for the shared correlation machinery:
/// prefix/suffix length, inclusive thresholds, any-entry proximity, a window of distinct counterparties.
struct SpamCorrelationTests {
    // MARK: - Address similarity

    /// EVM/Tron/Stellar are ungated, so they keep the 4-character match; Solana (gated) uses Android's 3
    @Test func matchLengthIsFourByDefaultAndThreeForSolana() throws {
        let cache = try makeCache(rows: [("0xabc000000000000000000000000000000000fed", 0, nil)])
        let context = context(from: "0xabc111111111111111111111111111111111fed", timestamp: 0)
        let normalize = SpamWrapper.addressNormalizer(blockchainType: .ethereum)

        #expect(AddressSimilarityCondition(cache: cache, normalize: normalize).evaluate(context) == 0)
        #expect(AddressSimilarityCondition(cache: cache, minMatchLength: 3, normalize: normalize).evaluate(context) == 8)
    }

    @Test func tronLeadingTIsStripped() throws {
        let cached = "TABC" + String(repeating: "x", count: 29) + "1"
        let incoming = "TABC" + String(repeating: "y", count: 29) + "2"
        let cache = try makeCache(blockchainType: .tron, rows: [(cached, 0, nil)])
        let context = context(blockchainType: .tron, from: incoming, timestamp: 0)

        // without stripping, "TABC" == "TABC" would score the prefix
        #expect(AddressSimilarityCondition(cache: cache, normalize: SpamWrapper.addressNormalizer(blockchainType: .tron)).evaluate(context) == 0)
    }

    /// The condition knows no chain: an address is compared as given, lowercased, unless the chain's
    /// normalizer says otherwise
    @Test func withoutNormalizerAddressesCompareAsGiven() throws {
        let cache = try makeCache(rows: [("0xabc000000000000000000000000000000000fed", 0, nil)])
        let context = context(from: "0xABC111111111111111111111111111111111FED", timestamp: 0)

        // "0xab" == "0xab" and "0fed" != "1fed": the shared "0x" scores the prefix
        #expect(AddressSimilarityCondition(cache: cache).evaluate(context) == 4)
    }

    @Test func chainNormalizers() {
        let evm = SpamWrapper.addressNormalizer(blockchainType: .ethereum)
        let tron = SpamWrapper.addressNormalizer(blockchainType: .tron)
        let near = SpamWrapper.addressNormalizer(blockchainType: .near)

        #expect(evm?("0xAbC") == "AbC")
        #expect(tron?("T" + String(repeating: "a", count: 33)) == String(repeating: "a", count: 33))
        // a NEAR name drops its top-level account, shared by every name under it
        #expect(near?("alice.near") == "alice")
        #expect(near?("pay.alice.tg") == "pay.alice")
        #expect(near?(String(repeating: "a", count: 64)) == String(repeating: "a", count: 64))
        #expect(near?("0xabc") == "abc")
        // Solana, XRP, Stellar compare as given; Tron's "T" rule no longer applies to them
        #expect(SpamWrapper.addressNormalizer(blockchainType: .solana) == nil)
        #expect(SpamWrapper.addressNormalizer(blockchainType: .xrp) == nil)
        #expect(SpamWrapper.addressNormalizer(blockchainType: .stellar) == nil)
    }

    // MARK: - Time / block correlation

    @Test func timeThresholdIsInclusive() throws {
        let cache = try makeCache(rows: [(Self.counterparty, 0, nil)])

        #expect(TimeCorrelationCondition(cache: cache).evaluate(context(timestamp: 1200)) == 3)
        #expect(TimeCorrelationCondition(cache: cache).evaluate(context(timestamp: 1201)) == 0)
    }

    @Test func blockThresholdIsInclusiveAndPreferred() throws {
        let cache = try makeCache(rows: [(Self.counterparty, 0, 100)])

        #expect(TimeCorrelationCondition(cache: cache).evaluate(context(timestamp: 999_999, blockHeight: 105)) == 4)
        #expect(TimeCorrelationCondition(cache: cache).evaluate(context(timestamp: 999_999, blockHeight: 106)) == 0)
    }

    /// The most recent entry is far away; an older one in the window is close enough
    @Test func anyEntryInWindowCorrelates() throws {
        let cache = try makeCache(rows: [("0xfar", 5000, nil), ("0xnear", 900, nil)])

        #expect(TimeCorrelationCondition(cache: cache).evaluate(context(timestamp: 1000)) == 3)
    }

    // MARK: - Window

    @Test func windowKeepsTenMostRecentDistinctAddresses() throws {
        let rows = (0 ..< 15).map { ("0xcounterparty\($0)", $0 * 10, Int?.none) }
        let cache = try makeCache(rows: rows)

        let window = cache.get(blockchainType: .ethereum)
        #expect(window.count == 10)
        #expect(window.first?.timestamp == 140)
    }

    /// A repeated counterparty moves to the front instead of taking a second slot
    @Test func addDedupsRepeatedAddress() throws {
        let cache = try makeCache(rows: [])
        let token = Self.ethToken

        for hash: UInt8 in [1, 2] {
            let record = EvmIncomingTransactionRecord(
                source: TransactionSource(blockchainType: .ethereum, meta: nil),
                transaction: EvmKit.Transaction(hash: Data([hash]), timestamp: Int(hash), isFailed: false),
                baseToken: token,
                from: Self.counterparty,
                value: AppValue(token: token, value: 1)
            )
            cache.add(record: record, accountId: Self.accountId)
        }

        let window = cache.get(blockchainType: .ethereum)
        #expect(window.count == 1)
        #expect(window.first?.timestamp == 2)
    }

    // MARK: - Own send vs scored record

    @Test func externalContractCallIsScoredNotTrusted() {
        let token = Self.ethToken
        let record = ExternalContractCallTransactionRecord(
            source: TransactionSource(blockchainType: .ethereum, meta: nil),
            transaction: EvmKit.Transaction(hash: Data([0x05]), timestamp: 1, isFailed: false),
            baseToken: token,
            incomingEvents: [TransferEvent(address: "0xsender", value: AppValue(token: token, value: 1))],
            outgoingEvents: [TransferEvent(address: "0xrecipient", value: AppValue(token: token, value: 1))],
            protected: false
        )

        #expect(OutputTransactionFactory.outgoingAddresses(from: record) == nil)
        #expect(OutputTransactionFactory.counterpartyAddresses(from: record) == ["0xrecipient"])
    }

    @Test func ownContractCallWithoutSentLegIsTrustedAndCachesSender() {
        let token = Self.ethToken
        let record = ContractCallTransactionRecord(
            source: TransactionSource(blockchainType: .ethereum, meta: nil),
            transaction: EvmKit.Transaction(hash: Data([0x06]), timestamp: 1, isFailed: false),
            baseToken: token,
            contractAddress: "0xcontract",
            method: nil,
            incomingEvents: [TransferEvent(address: "0xpool", value: AppValue(token: token, value: 1))],
            outgoingEvents: [],
            protected: false
        )

        #expect(OutputTransactionFactory.outgoingAddresses(from: record) == [])
        #expect(OutputTransactionFactory().cachedOutputs(from: record).map(\.address) == ["0xpool"])
    }

    // MARK: - A plugin's transaction summary

    @Test func unsignedSummaryHasNoOutgoingAddresses() {
        let send = summary(.send(value: value(1), to: "recipient", sentToSelf: false, memo: nil), signed: false)
        let call = summary(.contractCall(contract: "contract", method: nil, incoming: [], outgoing: [event("recipient", 1)]), signed: false)

        #expect(OutputTransactionFactory.outgoingAddresses(summary: send) == nil)
        #expect(OutputTransactionFactory.outgoingAddresses(summary: call) == nil)
    }

    @Test func signedSendGivesItsRecipientUnlessSentToSelf() {
        let send = summary(.send(value: value(1), to: "recipient", sentToSelf: false, memo: nil), signed: true)
        let sendToSelf = summary(.send(value: value(1), to: "self", sentToSelf: true, memo: nil), signed: true)

        #expect(OutputTransactionFactory.outgoingAddresses(summary: send) == ["recipient"])
        #expect(OutputTransactionFactory.outgoingAddresses(summary: sendToSelf) == [])
        #expect(OutputTransactionFactory.counterpartyAddresses(summary: send) == [])
    }

    @Test func signedContractCallGivesItsOutgoingLegs() {
        let call = summary(.contractCall(contract: "contract", method: "swap", incoming: [event("pool", 2)], outgoing: [event("first", 1), event("second", 1)]), signed: true)

        #expect(OutputTransactionFactory.outgoingAddresses(summary: call) == ["first", "second"])
    }

    @Test func receiveGivesItsSenderAsCounterparty() {
        let receive = summary(.receive(value: value(1), from: "sender", memo: nil), signed: false)

        #expect(OutputTransactionFactory.counterpartyAddresses(summary: receive) == ["sender"])
        #expect(OutputTransactionFactory.outgoingAddresses(summary: receive) == nil)
        #expect(OutputTransactionFactory.outgoingAddresses(summary: summary(receive.kind, signed: true)) == [])
    }

    @Test func contractCallCounterpartiesDropZeroValueOutgoingLegs() {
        let zeroOnly = summary(.contractCall(contract: "contract", method: nil, incoming: [event("pool", 1)], outgoing: [event("poisoner", 0)]), signed: false)
        let mixed = summary(.contractCall(contract: "contract", method: nil, incoming: [event("pool", 1)], outgoing: [event("poisoner", 0), event("recipient", 1)]), signed: false)

        #expect(OutputTransactionFactory.counterpartyAddresses(summary: zeroOnly) == ["pool"])
        #expect(OutputTransactionFactory.counterpartyAddresses(summary: mixed) == ["recipient"])
    }

    /// A plugin's record reaches the summary rules through the registry
    @Test func signedPluginSendRecordGivesItsRecipient() {
        let plugin = FakeSummaryPlugin(summary: summary(.send(value: value(1), to: "recipient.near", sentToSelf: false, memo: nil), signed: true))
        let registry = BlockchainRegistry(plugins: [plugin])
        let record = TransactionRecord(
            source: TransactionSource(blockchainType: FakeSummaryPlugin.blockchainType, meta: nil),
            uid: "uid",
            transactionHash: "hash",
            transactionIndex: 0,
            blockHeight: 1,
            confirmationsThreshold: nil,
            date: Date(timeIntervalSince1970: 1),
            failed: false
        )

        #expect(OutputTransactionFactory.outgoingAddresses(from: record, registry: registry) == ["recipient.near"])
    }

    private func summary(_ kind: TransactionSummary.Kind, signed: Bool) -> TransactionSummary {
        TransactionSummary(kind: kind, fee: nil, signedByAccount: signed, notProcessed: false)
    }

    private func value(_ amount: Decimal) -> AppValue {
        AppValue(token: Self.ethToken, value: amount)
    }

    private func event(_ address: String, _ amount: Decimal) -> TransferEvent {
        TransferEvent(address: address, value: value(amount))
    }
}

extension SpamCorrelationTests {
    private static let counterparty = "0x1111111111111111111111111111111111111111"
    private static let accountId = "spam-correlation-tests"

    private static let ethToken = Token(
        coin: Coin(uid: "ethereum", name: "Ethereum", code: "ETH"),
        blockchain: Blockchain(type: .ethereum, name: "Ethereum", explorerUrl: nil),
        type: .native,
        decimals: 18
    )

    private func makeCache(blockchainType: BlockchainType = .ethereum, rows: [(address: String, timestamp: Int, blockHeight: Int?)]) throws -> OutputTransactionCache {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("spam-correlation-tests-\(UUID().uuidString).sqlite").path
        let storage = try ScannedTransactionStorage(dbPool: DatabasePool(path: path))

        try storage.save(outgoingAddresses: rows.map {
            OutgoingAddress(address: $0.address, blockchainTypeUid: blockchainType.uid, accountUid: Self.accountId, timestamp: $0.timestamp, blockHeight: $0.blockHeight)
        })

        let cache = OutputTransactionCache(storage: storage)
        cache.loadCache(for: blockchainType, accountId: Self.accountId)
        return cache
    }

    private func context(blockchainType: BlockchainType = .ethereum, from: String = "0x9999999999999999999999999999999999999999", timestamp: Int, blockHeight: Int? = nil) -> SpamEvaluationContext {
        let info = SpamTransactionInfo(
            hash: "hash",
            blockchainType: blockchainType,
            timestamp: timestamp,
            blockHeight: blockHeight,
            events: TransferEvents(incoming: [TransferEvent(address: from, value: AppValue(token: Self.ethToken, value: 1))])
        )
        return SpamEvaluationContext(transaction: info)
    }
}

// MARK: - Shared value scoring over both legs (External records are now scored)

struct SpamSharedValueScoringTests {
    private static let usdt = Token(
        coin: Coin(uid: "tether", name: "Tether", code: "USDT"),
        blockchain: Blockchain(type: .ethereum, name: "Ethereum", explorerUrl: nil),
        type: .eip20(address: "0xusdt"),
        decimals: 6
    )

    /// Outgoing legs are stored negative; Android scores dust only for positive values
    @Test func negativeOutgoingLegNeverScoresAsDust() {
        let events = TransferEvents(
            incoming: [TransferEvent(address: "0xsender", value: AppValue(token: Self.usdt, value: 5))],
            outgoing: [TransferEvent(address: "0xrecipient", value: AppValue(token: Self.usdt, value: -0.05))]
        )

        #expect(LowAmountCondition().evaluate(context(events: events)) == 0)
    }

    @Test func positiveIncomingDustStillScores() {
        let events = TransferEvents(incoming: [TransferEvent(address: "0xsender", value: AppValue(token: Self.usdt, value: 0.05))])

        // a cent-sized stablecoin amount is a common test send: ordinary dust, not instant spam
        #expect(LowAmountCondition().evaluate(context(events: events)) == 3)
    }

    @Test func stablecoinDustBelowTenthOfCentIsSpam() throws {
        let events = try TransferEvents(incoming: [TransferEvent(address: "0xsender", value: AppValue(token: Self.usdt, value: #require(Decimal(string: "0.0001"))))])

        #expect(LowAmountCondition().evaluate(context(events: events)) == 7)
    }

    private func context(events: TransferEvents) -> SpamEvaluationContext {
        SpamEvaluationContext(transaction: SpamTransactionInfo(hash: "hash", blockchainType: .ethereum, timestamp: 0, blockHeight: nil, events: events))
    }
}

/// Describes every record of its blockchain with one fixed summary.
private final class FakeSummaryPlugin: BlockchainPlugin, TransactionPresentationCapability {
    static let blockchainType = BlockchainType.unsupported(uid: "fake-summary-chain")

    let id = "fake-summary"
    let descriptors = [BlockchainDescriptor(type: FakeSummaryPlugin.blockchainType, family: "fake-summary")]

    private let fixedSummary: TransactionSummary

    init(summary: TransactionSummary) {
        fixedSummary = summary
    }

    func bootstrap(context _: PluginContext) throws {}

    func summary(record _: TransactionRecord) -> TransactionSummary? {
        fixedSummary
    }
}
