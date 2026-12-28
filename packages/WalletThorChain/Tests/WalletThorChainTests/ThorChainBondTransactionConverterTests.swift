import BigInt
import Foundation
import MarketKit
import Testing
import ThorChainKit
@testable import WalletCore
@testable import WalletThorChain

/// The transactions have the shape the kit stores for real mainnet Midgard actions.
struct ThorChainBondTransactionConverterTests {
    private static let own = BondTestSupport.own
    private static let node = BondTestSupport.node
    private static let bondModule = BondTestSupport.bondModule

    @Test func bondIsOneBondRecordWithTheWalletsAmount() throws {
        let record = try Self.bond(
            type: "bond", memo: "BOND:\(Self.node)", incoming: [(Self.own, 31_300_000_000_000)], outgoing: [(Self.bondModule, 31_300_000_000_000)]
        )

        #expect(record.action == .bond)
        #expect(record.nodeAddress == Self.node)
        #expect(record.value.value == -313_000)
        #expect(record.value.token?.coin.uid == "thorchain")
        #expect(record.uid == String(repeating: "A", count: 64) + "-bond")
        #expect(!record.failed)
    }

    /// Midgard puts no coins on the user's side of an unbond, and names the bond module on the side with the returned amount
    @Test func unbondShowsWhatWasReturnedNotTheMemo() throws {
        let part = try Self.bond(type: "unbond", memo: "UNBOND:\(Self.node):10000000000000", outgoing: [(Self.bondModule, 9_000_000_000_000)])
        #expect(part.action == .unbond)
        #expect(part.nodeAddress == Self.node)
        #expect(part.value.value == 90000)

        let whole = try Self.bond(type: "unbond", memo: "UNBOND:\(Self.node):0", outgoing: [(Self.bondModule, 59_573_523)])
        #expect(whole.value.value == Decimal(string: "0.59573523"))
    }

    @Test func failedActionsStayBondsAndAreMarkedFailed() throws {
        let bond = try Self.bond(type: "failed", memo: "BOND:\(Self.node)", incoming: [(Self.own, 150_000_000)], status: "failed")
        #expect(bond.action == .bond)
        #expect(bond.failed)
        #expect(bond.value.value == -1.5)

        // nothing came back: the row shows the amount that was asked for
        let unbond = try Self.bond(type: "failed", memo: "UNBOND:\(Self.node):10000000000000", status: "failed")
        #expect(unbond.action == .unbond)
        #expect(unbond.failed)
        #expect(unbond.value.value == 100_000)
    }

    @Test func locallySentWholeUnbondShowsTheExpectedAmount() throws {
        let record = try Self.bond(
            type: "unbond", memo: "UNBOND:\(Self.node):0", outgoing: [(Self.node, 100_000_000)], status: "pending", blockHeight: 0
        )

        #expect(record.value.value == 1)
        #expect(!record.failed)
    }

    /// Midgard lists a bond under the node's address too
    @Test func anotherProvidersBondToThisWalletsNodeIsNotShown() throws {
        let records = try Self.converter().transactionRecords(from: BondTestSupport.transaction(
            type: "bond", memo: "BOND:\(Self.own)", incoming: [(BondTestSupport.otherNode, 100_000_000)], outgoing: [(Self.bondModule, 100_000_000)]
        ))

        #expect(records.isEmpty)
    }

    @Test func anotherProvidersUnbondFromThisWalletsNodeIsNotShown() throws {
        func count(memo: String, outgoing: String, status: String = "success", blockHeight: Int64 = 20_222_318) throws -> Int {
            try Self.converter().transactionRecords(from: BondTestSupport.transaction(
                type: "unbond", memo: memo, outgoing: [(outgoing, 100_000_000)], status: status, blockHeight: blockHeight
            )).count
        }

        let memo = "UNBOND:\(Self.own):100000000"
        #expect(try count(memo: memo, outgoing: Self.bondModule) == 0)
        #expect(try count(memo: memo + ":\(BondTestSupport.otherNode)", outgoing: Self.bondModule) == 0)
        // this account's own: the provider named, the receiver, or the sender
        #expect(try count(memo: memo + ":\(Self.own)", outgoing: Self.bondModule) == 1)
        #expect(try count(memo: memo, outgoing: Self.own) == 1)
        #expect(try count(memo: memo, outgoing: Self.own, status: "pending", blockHeight: 0) == 1)
    }

    @Test func unbondMadeForAnotherProviderNamesIt() throws {
        let provider = BondTestSupport.otherNode
        let foreign = try Self.bond(type: "unbond", memo: "UNBOND:\(Self.node):0:\(provider)", outgoing: [(Self.bondModule, 6_774_236)])
        #expect(foreign.recipient == provider)

        let own = try Self.bond(type: "unbond", memo: "UNBOND:\(Self.node):5:\(Self.own.uppercased())", outgoing: [(Self.bondModule, 5)])
        #expect(own.recipient == nil)

        let bond = try Self.bond(type: "bond", memo: "BOND:\(Self.node):\(provider):500", incoming: [(Self.own, 100_000_000)])
        #expect(bond.recipient == nil)
    }

    /// a memo is free text on a plain transfer: only the action type makes it a bond
    @Test func sendWithABondMemoStaysASend() throws {
        let record = try Self.send(memo: "BOND:\(Self.node)", to: Self.node)
        #expect(record.to == Self.node)
        #expect(record.value.value == Decimal(string: "-0.1"))

        // nor does failing make it one
        let failed = try Self.send(memo: "BOND:\(Self.node)", to: Self.node, status: "failed")
        #expect(failed.failed)
        #expect(failed.to == Self.node)
    }

    @Test func locallySentBondThatFailedStaysABond() throws {
        let record = try Self.bond(type: "bond", memo: "BOND:\(Self.node)", incoming: [(Self.own, 150_000_000)], status: "failed", blockHeight: 0)
        #expect(record.action == .bond)
        #expect(record.failed)
    }

    @Test func filtersFollowTheDirectionOfTheRune() throws {
        func filters(_ record: ThorChainTransactionRecord) -> [TransactionTypeFilter] {
            [.all, .incoming, .outgoing].filter { ThorChainTransactionsAdapter.matches(record: record, filter: $0) }
        }

        #expect(try filters(Self.send(memo: "thanks", to: Self.node)) == [.all, .outgoing])
        #expect(try filters(Self.bond(type: "bond", memo: "BOND:\(Self.node)", incoming: [(Self.own, 100_000_000)])) == [.all, .outgoing])
        #expect(try filters(Self.bond(type: "unbond", memo: "UNBOND:\(Self.node):5", outgoing: [(Self.bondModule, 5)])) == [.all, .incoming])

        // paid to another provider: neither spent nor received by the account
        let foreign = "UNBOND:\(Self.node):5:\(BondTestSupport.otherNode)"
        #expect(try filters(Self.bond(type: "unbond", memo: foreign, outgoing: [(Self.bondModule, 5)])) == [.all])
    }

    /// Maya's memo is UNBOND:<asset>:<liquidity units>:<node>, and the units leave as "MAYA.CACAO"
    @Test func mayaUnbondOfLiquidityUnitsTakesTheGenericPath() throws {
        let own = "maya1gldel9ltf7tlmfrtuual8f05z20ds00kwk90gd"
        let converter = try Self.converter(address: own, network: .mayaMainnet, blockchainType: .mayaChain, decimals: 10)
        let records = converter.transactionRecords(from: BondTestSupport.transaction(
            type: "unbond", memo: "UNBOND:BTC.BTC:455300000000000:maya1hv34rnqhh9nv0cqpfglaq7j77d6a72jca573sz",
            incoming: [(own, 1_000_000_000)], outgoing: [("maya17gw75axcnr8747pkanye45pnrwk7p9c3chd5xu", 455_300_000_000_000)], asset: "MAYA.CACAO"
        ))

        #expect(records.count == 1)
        let record = try #require(records.first as? ThorChainOutgoingTransactionRecord)
        #expect(record.value.value == Decimal(string: "-0.1"))
    }

    /// it takes both the address and a memo made for this wallet
    @Test func whitelistRequestIsAMarkedSend() throws {
        let memo = "TB:WHT:\(Self.node):\(Self.own):100000000000"

        #expect(try Self.send(memo: memo, to: RunebondConfig.address).whitelistRequest)
        #expect(try !Self.send(memo: "thanks", to: RunebondConfig.address).whitelistRequest)
        #expect(try !Self.send(memo: memo, to: Self.node).whitelistRequest)
        #expect(try !Self.send(memo: "TB:WHT:\(Self.node):\(BondTestSupport.otherNode):100000000000", to: RunebondConfig.address).whitelistRequest)
    }

    // MARK: - support

    private static func bond(
        type: String, memo: String, incoming: [(String, BigUInt)] = [], outgoing: [(String, BigUInt)] = [], status: String = "success",
        blockHeight: Int64 = 20_222_318
    ) throws -> ThorChainBondTransactionRecord {
        let records = try converter().transactionRecords(from: BondTestSupport.transaction(
            type: type, memo: memo, incoming: incoming, outgoing: outgoing, status: status, blockHeight: blockHeight
        ))
        #expect(records.count == 1)
        return try #require(records.first as? ThorChainBondTransactionRecord)
    }

    private static func send(memo: String, to: String, status: String = "success") throws -> ThorChainOutgoingTransactionRecord {
        let records = try converter().transactionRecords(from: BondTestSupport.transaction(
            type: "send", memo: memo, incoming: [(own, 10_000_000)], outgoing: [(to, 10_000_000)], status: status
        ))
        return try #require(records.first as? ThorChainOutgoingTransactionRecord)
    }

    private static func converter(
        address: String = own, network: ThorChainKit.Network = .mainnet, blockchainType: BlockchainType = .thorChain, decimals: Int = 8
    ) throws -> ThorChainTransactionConverter {
        try ThorChainTransactionConverter(
            source: TransactionSource(blockchainType: blockchainType, meta: nil),
            baseToken: Token(
                coin: Coin(uid: blockchainType == .thorChain ? "thorchain" : "cacao", name: "Native", code: "NATIVE"),
                blockchain: Blockchain(type: blockchainType, name: "Native", explorerUrl: nil),
                type: .native,
                decimals: decimals
            ),
            coinManager: NoTokensCoinManager(),
            thorChainKitWrapper: ThorChainKitWrapper(thorChainKit: BondTestSupport.kit(address: address, network: network), signer: nil)
        )
    }
}

private struct NoTokensCoinManager: ICoinManager {
    func token(query _: TokenQuery) throws -> Token? {
        nil
    }
}
