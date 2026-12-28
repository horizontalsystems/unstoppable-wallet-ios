import Foundation

/// Which nodes the Bonding page leaves out because the user hid them. A node stays on the page for as long as it lists the
/// account as a bond provider, which only its operator can end. Only a node holding none of the account's RUNE can be
/// hidden: bonded RUNE is part of the balance.
public enum ThorChainHiddenNodes {
    public static func canHide(_ bond: ThorChainBond) -> Bool {
        bond.amount == 0
    }

    public static func isHidden(_ bond: ThorChainBond, hidden: Set<String>) -> Bool {
        canHide(bond) && hidden.contains(bond.nodeAddress)
    }

    /// `hidden` without the nodes that now hold a bond: bonding to a node brings it back for good. A hidden node missing
    /// from `bonds` is kept, as the list can come up short while it loads.
    public static func withoutBonded(hidden: Set<String>, bonds: [ThorChainBond]) -> Set<String> {
        hidden.subtracting(bonds.filter { !canHide($0) }.map(\.nodeAddress))
    }
}
