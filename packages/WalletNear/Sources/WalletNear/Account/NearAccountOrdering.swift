import BigInt

/// The order, the default choice and the warnings of the NEAR account picker (Android `NearAccountPickerViewModel`).
/// Pure: any thread.
public enum NearAccountOrdering {
    enum Group: Int, Sendable {
        case namedOwn
        case namedShared
        case implicitOwn
        case implicitLost
    }

    public enum Warning: Equatable, Sendable {
        case accessLost
        case otherFullAccessKeys
        case contract
    }

    /// Spec 2026-10-13 §6.3: a key anyone can add to their own account must not make that account
    /// the default. Full-access keys only, as Android counts them.
    static func group(_ account: NearAccountCandidate) -> Group {
        if account.isImplicit {
            return account.accessLost == true ? .implicitLost : .implicitOwn
        }

        guard let hasContract = account.hasContract, let otherFullAccessKeys = account.otherFullAccessKeys else {
            return .namedShared
        }

        return hasContract || otherFullAccessKeys ? .namedShared : .namedOwn
    }

    /// The list: own named accounts, shared named ones, the implicit one, a lost implicit one; richest first in each.
    public static func ordered(_ accounts: [NearAccountCandidate]) -> [NearAccountCandidate] {
        accounts.enumerated()
            .sorted { lhs, rhs in
                let lhsGroup = group(lhs.element)
                let rhsGroup = group(rhs.element)
                if lhsGroup != rhsGroup {
                    return lhsGroup.rawValue < rhsGroup.rawValue
                }
                let lhsAvailable = lhs.element.available ?? 0
                let rhsAvailable = rhs.element.available ?? 0
                if lhsAvailable != rhsAvailable {
                    return lhsAvailable > rhsAvailable
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// The default choice: an own named account, else the own implicit one, else a shared named one, else the lost implicit one.
    public static func preselected(_ accounts: [NearAccountCandidate]) -> String? {
        let ordered = ordered(accounts)

        for group in [Group.namedOwn, .implicitOwn, .namedShared, .implicitLost] {
            if let account = ordered.first(where: { self.group($0) == group }) {
                return account.accountId
            }
        }

        return nil
    }

    public static func warnings(_ account: NearAccountCandidate) -> [Warning] {
        var warnings = [Warning]()

        if account.accessLost == true {
            warnings.append(.accessLost)
        } else if account.otherFullAccessKeys == true {
            warnings.append(.otherFullAccessKeys)
        }
        if account.hasContract == true {
            warnings.append(.contract)
        }

        return warnings
    }

    /// A long account id cut to its first and last four characters, as the picker shows an implicit account.
    public static func shortened(_ accountId: String) -> String {
        guard accountId.count > 9 else {
            return accountId
        }

        return String(accountId.prefix(4)) + "..." + String(accountId.suffix(4))
    }
}
