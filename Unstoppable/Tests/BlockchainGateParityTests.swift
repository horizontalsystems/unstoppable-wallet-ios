import MarketKit
import Testing
@testable import WalletCore

/// Freezes the per-chain feature gates of every supported blockchain, so moving them from literal lists
/// into descriptor flags cannot change an answer. The literals were taken from the lists before they moved.
struct BlockchainGateParityTests {
    @Test(arguments: rows)
    func chainGates(row: BlockchainGateParityRow) throws {
        try #require(Core.instance != nil)

        let type = row.type
        let uid = type.uid

        #expect(type.isEvm == row.isEvm, "\(uid) isEvm")
        #expect(type.removeScheme == row.removeScheme, "\(uid) removeScheme")
        #expect(type.usesSingleTransactionSource == row.usesSingleTransactionSource, "\(uid) usesSingleTransactionSource")
        #expect(type.supportsTransactionContactFilter == row.supportsTransactionContactFilter, "\(uid) supportsTransactionContactFilter")
        #expect(type.supportsPhishingCheck == row.supportsPhishingCheck, "\(uid) supportsPhishingCheck")
        #expect(type.supportsHashDitCheck == row.supportsHashDitCheck, "\(uid) supportsHashDitCheck")
        #expect(type.supportsPrivateSend == row.supportsPrivateSend, "\(uid) supportsPrivateSend")
        #expect(type.excludedFromSwapPrivateSend == row.excludedFromSwapPrivateSend, "\(uid) excludedFromSwapPrivateSend")
    }

    @Test func coversEverySupportedType() throws {
        try #require(Core.instance != nil)

        #expect(rows.map(\.type) == BlockchainType.supported)
    }

    @Test func privateSendUnsupportedTypes() throws {
        try #require(Core.instance != nil)

        #expect(PrivateSendHandlerProvider.unsupportedBlockchainTypes == [.xrp, .stellar])
    }
}

struct BlockchainGateParityRow: CustomTestStringConvertible {
    let type: BlockchainType
    let isEvm: Bool
    let removeScheme: Bool
    let usesSingleTransactionSource: Bool
    let supportsTransactionContactFilter: Bool
    let supportsPhishingCheck: Bool
    let supportsHashDitCheck: Bool
    let supportsPrivateSend: Bool
    let excludedFromSwapPrivateSend: Bool

    var testDescription: String {
        type.uid
    }
}

private let rows: [BlockchainGateParityRow] = [
    .init(type: .bitcoin, isEvm: false, removeScheme: true, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .bitcoinCash, isEvm: false, removeScheme: false, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .ecash, isEvm: false, removeScheme: false, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .litecoin, isEvm: false, removeScheme: true, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .dash, isEvm: false, removeScheme: true, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .zcash, isEvm: false, removeScheme: true, usesSingleTransactionSource: false, supportsTransactionContactFilter: true, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: true),
    .init(type: .monero, isEvm: false, removeScheme: true, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: true),
    .init(type: .zano, isEvm: false, removeScheme: true, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: true),
    .init(type: .ethereum, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: true, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .polygon, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: true, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .avalanche, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .optimism, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .arbitrumOne, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .gnosis, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .fantom, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .base, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .zkSync, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .robinhood, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .arc, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .binanceSmartChain, isEvm: true, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: true, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .tron, isEvm: false, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .thorChain, isEvm: false, removeScheme: false, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .mayaChain, isEvm: false, removeScheme: false, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .ton, isEvm: false, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .stellar, isEvm: false, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: false, excludedFromSwapPrivateSend: false),
    .init(type: .xrp, isEvm: false, removeScheme: true, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: false, excludedFromSwapPrivateSend: false),
    .init(type: .near, isEvm: false, removeScheme: false, usesSingleTransactionSource: true, supportsTransactionContactFilter: true, supportsPhishingCheck: true, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
    .init(type: .solana, isEvm: false, removeScheme: true, usesSingleTransactionSource: false, supportsTransactionContactFilter: false, supportsPhishingCheck: false, supportsHashDitCheck: false, supportsPrivateSend: true, excludedFromSwapPrivateSend: false),
]
