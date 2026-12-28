import BigInt
import Foundation
import Testing
import ThorChainKit
@testable import WalletCore
@testable import WalletThorChain

struct ThorChainBondRulesTests {
    // MARK: - amounts

    @Test func amountsAreConvertedExactlyOrRefused() throws {
        #expect(try ThorChainBondAmounts.baseUnits(1.5, decimals: 8) == 150_000_000)
        #expect(try ThorChainBondAmounts.baseUnits(Self.decimal("0.00000001"), decimals: 8) == 1)
        #expect(try ThorChainBondAmounts.baseUnits(0, decimals: 8) == 0)
        #expect(try ThorChainBondAmounts.baseUnits(Self.decimal("500000000.12345678"), decimals: 8) == 50_000_000_012_345_678)

        for string in ["0.000000001", "1.000000001", "0.123456789", "-1"] {
            #expect(throws: ThorChainBondError.tooPrecise) { try ThorChainBondAmounts.baseUnits(Self.decimal(string), decimals: 8) }
        }
    }

    @Test func onlyDigitsBelowABaseUnitAreTooPrecise() {
        #expect(ThorChainBondAmounts.isTooPrecise(Self.decimal("0.000000001"), decimals: 8))
        #expect(!ThorChainBondAmounts.isTooPrecise(Self.decimal("0.00000001"), decimals: 8))
        #expect(!ThorChainBondAmounts.isTooPrecise(Self.decimal("1000.000000000000"), decimals: 8))
        #expect(!ThorChainBondAmounts.isTooPrecise(nil, decimals: 8))
    }

    /// an unread list is the lack of an answer, also when it holds the node just bonded to
    @Test func totalIsUnknownUntilTheNodesWereRead() {
        let bonds = [Self.bond(amount: 2), Self.bond(BondTestSupport.otherNode, amount: 3)]

        #expect(ThorChainBondAmounts.total(bonds: bonds, known: true) == 5)
        #expect(ThorChainBondAmounts.total(bonds: [], known: true) == 0)
        #expect(ThorChainBondAmounts.total(bonds: [], known: false) == nil)
        #expect(ThorChainBondAmounts.total(bonds: bonds, known: false) == nil)
    }

    // MARK: - refusals

    @Test func eachRuleRefuses() {
        #expect(Self.error(.bond, state: .notANode, node: nil) == .notANode)
        #expect(Self.error(.bond, state: .failed, node: nil) == .nodeUnavailable)
        #expect(Self.error(.bond, unsettled: true) == .unsettled)
        #expect(Self.error(.bond, node: Self.node(canBond: false)) == .notWhitelisted)
        #expect(Self.error(.bond, node: Self.node(status: .ready)) == .nodeReady)
        #expect(Self.error(.unbond, node: Self.node(status: .active, bonded: 3)) == .nodeActive)
        #expect(Self.error(.unbond, node: Self.node(status: .ready, bonded: 3)) == .nodeActive)
        #expect(Self.error(.unbond, node: Self.node(bonded: 3), amount: Self.decimal("0.000000001")) == .tooPrecise)
        #expect(Self.error(.unbond, node: Self.node(bonded: 3), spendable: Self.decimal("0.01")) == .insufficientFee)
        #expect(Self.error(.bond, amount: Self.decimal("4.99")) == .insufficientBalance)
        #expect(Self.error(.unbond, node: Self.node(bonded: 3), amount: 4) == .insufficientBalance)
    }

    @Test func aBondThatFitsIsAllowed() {
        #expect(Self.error(.bond, amount: Self.decimal("4.98")) == nil)
        // an active node takes bonds
        #expect(Self.error(.bond, node: Self.node(status: .active)) == nil)
        #expect(Self.error(.unbond, node: Self.node(bonded: 3), amount: 3) == nil)
        // nothing to check yet
        #expect(Self.error(.bond, state: .loading, node: nil, amount: nil) == nil)
    }

    @Test func theFirstBrokenRuleIsTold() {
        let refusing = Self.node(status: .ready, canBond: false)
        let tooPrecise = Self.decimal("9.000000001")

        #expect(Self.error(.bond, node: refusing, unsettled: true, amount: tooPrecise, spendable: 0) == .unsettled)
        #expect(Self.error(.bond, node: refusing, amount: tooPrecise, spendable: 0) == .notWhitelisted)
        #expect(Self.error(.bond, node: Self.node(status: .ready), amount: tooPrecise, spendable: 0) == .nodeReady)
        #expect(Self.error(.bond, amount: tooPrecise, spendable: 0) == .tooPrecise)
        #expect(Self.error(.bond, amount: 9, spendable: 0) == .insufficientFee)
    }

    @Test func availableIsSpendableLessTheFeeOrTheBond() {
        func available(_ action: ThorChainBondAction, spendable: Decimal = 5, node: ThorChainNode?, storedBond: Decimal? = nil) -> Decimal? {
            ThorChainBondRules.available(action: action, spendable: spendable, fee: Self.fee, node: node, storedBond: storedBond)
        }

        #expect(available(.bond, node: nil) == Self.decimal("4.98"))
        #expect(available(.bond, spendable: Self.decimal("0.01"), node: nil) == 0)
        #expect(available(.unbond, node: Self.node(bonded: 3), storedBond: 2) == 3)
        #expect(available(.unbond, node: nil, storedBond: 2) == 2)
        #expect(available(.unbond, node: nil) == nil)
    }

    // MARK: - whole bond

    /// zero is the chain's word for everything: only an amount that covers the figure shown may become it
    @Test func onlyTheWholeShownBondIsSignedAsZero() throws {
        func shownBond(_ action: ThorChainBondAction = .unbond, earlier: Decimal? = nil, amount: Decimal?, available: Decimal?) -> Decimal? {
            ThorChainBondRules.shownBond(earlier: earlier, action: action, amount: amount, available: available)
        }

        #expect(shownBond(amount: 3, available: 3) == 3)
        #expect(shownBond(amount: Self.decimal("2.99999999"), available: 3) == nil)
        #expect(shownBond(amount: 4, available: 3) == nil)
        #expect(shownBond(amount: 3, available: nil) == nil)
        #expect(shownBond(amount: nil, available: nil) == nil)
        #expect(shownBond(amount: 0, available: 0) == nil)
        #expect(shownBond(.bond, amount: 3, available: 3) == nil)
        // "all" does not become a part when the bond grows: the form refuses it until the amount is chosen again
        let kept = shownBond(earlier: 3, amount: 3, available: Self.decimal("3.1"))
        #expect(kept == 3)
        #expect(Self.error(.unbond, node: Self.node(bonded: Self.decimal("3.1")), amount: 3, shownBond: kept) == .bondChanged)

        #expect(try ThorChainBondRules.unbondUnits(amount: 3, wholeBond: true, decimals: 8) == 0)
        #expect(try ThorChainBondRules.unbondUnits(amount: 1.5, wholeBond: false, decimals: 8) == 150_000_000)
        #expect(throws: ThorChainBondError.tooPrecise) { try ThorChainBondRules.unbondUnits(amount: 0, wholeBond: false, decimals: 8) }
        #expect(throws: ThorChainBondError.tooPrecise) {
            try ThorChainBondRules.unbondUnits(amount: Self.decimal("0.000000001"), wholeBond: false, decimals: 8)
        }
    }

    /// the whole present bond is returned: it must be the one the user saw
    @Test func aWholeBondThatChangedIsNotSigned() {
        let node = Self.node(bonded: 3)

        #expect(Self.error(.unbond, node: node, amount: 3, shownBond: 3) == nil)
        #expect(Self.error(.unbond, node: node, amount: Self.decimal("2.99999999"), shownBond: Self.decimal("2.99999999")) == .bondChanged)
        #expect(Self.error(.unbond, node: node, amount: Self.decimal("3.00000001"), shownBond: Self.decimal("3.00000001")) == .bondChanged)
        // a part is a part of any bond that covers it
        #expect(Self.error(.unbond, node: node, amount: 2) == nil)
        #expect(Self.error(.unbond, node: node, amount: 4) == .insufficientBalance)
        // what stands in the way on the node is told first
        #expect(Self.error(.unbond, node: node, unsettled: true, amount: 2, shownBond: 2) == .unsettled)
    }

    // MARK: - reading again

    /// a history that is published over and over must not keep the form waiting
    @Test func aHistoryChangeAloneAsksForOneMoreRead() {
        func again(_ before: Bool, _ after: Bool, historyChanged: Bool, followUp: Bool) -> Bool {
            ThorChainBondRules.needsAnotherRead(unsettledBefore: before, unsettled: after, historyChanged: historyChanged, followUp: followUp)
        }

        #expect(again(false, false, historyChanged: true, followUp: false))
        #expect(!again(false, false, historyChanged: true, followUp: true))
        #expect(!again(true, true, historyChanged: true, followUp: true))
        #expect(!again(false, false, historyChanged: false, followUp: false))
        // an outcome moved the bond, whichever read it fell into
        #expect(again(true, false, historyChanged: false, followUp: false))
        #expect(again(true, false, historyChanged: true, followUp: true))
    }

    // MARK: - unsettled

    @Test func aSentBondWithoutAnOutcomeHoldsItsNode() {
        #expect(Self.unsettled(type: "bond", memo: "BOND:\(BondTestSupport.node)"))
        #expect(Self.unsettled(type: "unbond", memo: "UNBOND:\(BondTestSupport.node):0"))
        // the same address, whatever its case
        #expect(Self.unsettled(type: "bond", memo: "BOND:\(BondTestSupport.node)", nodeAddress: BondTestSupport.node.uppercased()))

        #expect(!Self.unsettled(type: "bond", memo: "BOND:\(BondTestSupport.otherNode)"))
        #expect(!Self.unsettled(type: "send", memo: "BOND:\(BondTestSupport.node)"))
        // reported by Midgard, settled, or left behind by an indexer that is out
        #expect(!Self.unsettled(type: "bond", memo: "BOND:\(BondTestSupport.node)", blockHeight: 5))
        #expect(!Self.unsettled(type: "bond", memo: "BOND:\(BondTestSupport.node)", status: "failed"))
        #expect(!Self.unsettled(type: "bond", memo: "BOND:\(BondTestSupport.node)", age: 3601))
        #expect(Self.unsettled(type: "bond", memo: "BOND:\(BondTestSupport.node)", age: 3599))
    }

    // MARK: - hidden nodes

    @Test func onlyNodesWithoutABondAreHidden() {
        let hidden: Set<String> = [BondTestSupport.node, BondTestSupport.otherNode]

        #expect(ThorChainHiddenNodes.isHidden(Self.bond(amount: 0), hidden: hidden))
        #expect(!ThorChainHiddenNodes.isHidden(Self.bond(amount: 1), hidden: hidden))
        #expect(!ThorChainHiddenNodes.isHidden(Self.bond(amount: 0), hidden: []))

        // bonding brings a node back for good; one missing from the list is kept, as the list can come up short
        #expect(ThorChainHiddenNodes.withoutBonded(hidden: hidden, bonds: [Self.bond(amount: 1)]) == [BondTestSupport.otherNode])
        #expect(ThorChainHiddenNodes.withoutBonded(hidden: hidden, bonds: []) == hidden)
    }

    // MARK: - support

    private static let fee = decimal("0.02")

    private static func decimal(_ string: String) -> Decimal {
        Decimal(string: string)!
    }

    private static func bond(_ nodeAddress: String = BondTestSupport.node, amount: Decimal) -> ThorChainBond {
        ThorChainBond(nodeAddress: nodeAddress, amount: amount, status: .standby)
    }

    private static func node(status: ThorChainKit.NodeStatus = .standby, canBond: Bool = true, bonded: Decimal = 0) -> ThorChainNode {
        ThorChainNode(
            address: BondTestSupport.node, status: status.walletStatus, operatorFeePercent: 10, canBond: canBond, takesBonds: status.canBond,
            returnsBonds: status.canUnbond, bonded: bonded, totalBond: 100, pendingReward: 0
        )
    }

    private static func error(
        _ action: ThorChainBondAction, state: ThorChainBondRules.NodeState = .loaded, node: ThorChainNode? = node(), unsettled: Bool = false,
        amount: Decimal? = 1, spendable: Decimal = 5, shownBond: Decimal? = nil
    ) -> ThorChainBondError? {
        ThorChainBondRules.error(
            action: action, nodeState: state, node: node, unsettled: unsettled, amount: amount, spendable: spendable, fee: fee, storedBond: nil,
            shownBond: shownBond, decimals: 8
        )
    }

    private static func unsettled(
        type: String, memo: String, status: String = "pending", blockHeight: Int64 = 0, age: TimeInterval = 60, nodeAddress: String = BondTestSupport.node
    ) -> Bool {
        let now = Date(timeIntervalSince1970: 1_797_421_515)
        let transaction = BondTestSupport.transaction(
            type: type, memo: memo, status: status, blockHeight: blockHeight, timestamp: now.addingTimeInterval(-age)
        )
        return ThorChainUnsettledBonds.exists(transactions: [transaction], nodeAddress: nodeAddress, now: now)
    }
}
