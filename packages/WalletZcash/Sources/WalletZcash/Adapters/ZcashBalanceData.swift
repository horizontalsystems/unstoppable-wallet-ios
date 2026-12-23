import Foundation
import GRDB
import WalletCore

class ZcashBalanceData: Record, Equatable {
    static func empty(id: String) -> ZcashBalanceData {
        ZcashBalanceData(id: id, full: 0, available: 0, transparent: 0, orchard: 0)
    }

    let id: String
    let full: Decimal
    let available: Decimal
    let transparent: Decimal
    let orchard: Decimal
    /// Post-quantum transparent funds (public on the blockchain), kept apart from `full` and `transparent`:
    /// they are neither private nor shieldable.
    let quantumSafeSpendable: Decimal
    let quantumSafeChangePending: Decimal
    let quantumSafeValuePending: Decimal

    var quantumSafe: Decimal {
        quantumSafeSpendable + quantumSafeChangePending + quantumSafeValuePending
    }

    init(
        id: String, full: Decimal, available: Decimal, transparent: Decimal, orchard: Decimal,
        quantumSafeSpendable: Decimal = 0, quantumSafeChangePending: Decimal = 0, quantumSafeValuePending: Decimal = 0
    ) {
        self.id = id
        self.full = full
        self.available = available
        self.transparent = transparent
        self.orchard = orchard
        self.quantumSafeSpendable = quantumSafeSpendable
        self.quantumSafeChangePending = quantumSafeChangePending
        self.quantumSafeValuePending = quantumSafeValuePending

        super.init()
    }

    /// available is everything the user will be able to spend: now, once confirmed, or once the transparent
    /// funds are shielded (spec 2026-10-14 §5.0); `available` itself stays the private spendable balance.
    /// The post-quantum funds a payment can spend now are part of it: a send, a swap and a deposit draw on them,
    /// with a warning that they are public, when the private funds do not cover the payment. They are not
    /// shieldable.
    var balanceData: BalanceData {
        BalanceData(
            total: full + transparent + quantumSafe,
            available: ZcashShieldHelper.balance(available: available, full: full, transparent: transparent, threshold: ZcashAdapter.minimalThreshold)
                + max(0, quantumSafeSpendable)
        )
    }

    override class var databaseTableName: String {
        "zCashBalanceData"
    }

    enum Columns: String, ColumnExpression, CaseIterable {
        case id
        case full
        case available
        case transparent
        case orchard
        case quantumSafeSpendable
        case quantumSafeChangePending
        case quantumSafeValuePending
    }

    required init(row: Row) throws {
        id = row[Columns.id]
        full = row[Columns.full]
        available = row[Columns.available]
        transparent = row[Columns.transparent]
        orchard = row[Columns.orchard]
        quantumSafeSpendable = row[Columns.quantumSafeSpendable]
        quantumSafeChangePending = row[Columns.quantumSafeChangePending]
        quantumSafeValuePending = row[Columns.quantumSafeValuePending]

        try super.init(row: row)
    }

    override func encode(to container: inout PersistenceContainer) throws {
        container[Columns.id] = id
        container[Columns.full] = full
        container[Columns.available] = available
        container[Columns.transparent] = transparent
        container[Columns.orchard] = orchard
        container[Columns.quantumSafeSpendable] = quantumSafeSpendable
        container[Columns.quantumSafeChangePending] = quantumSafeChangePending
        container[Columns.quantumSafeValuePending] = quantumSafeValuePending
    }

    static func == (lhs: ZcashBalanceData, rhs: ZcashBalanceData) -> Bool {
        lhs.id == rhs.id &&
            lhs.full == rhs.full &&
            lhs.available == rhs.available &&
            lhs.transparent == rhs.transparent &&
            lhs.orchard == rhs.orchard &&
            lhs.quantumSafeSpendable == rhs.quantumSafeSpendable &&
            lhs.quantumSafeChangePending == rhs.quantumSafeChangePending &&
            lhs.quantumSafeValuePending == rhs.quantumSafeValuePending
    }
}
