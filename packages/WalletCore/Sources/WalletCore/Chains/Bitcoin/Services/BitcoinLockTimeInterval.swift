import Hodler

/// How long a time-locked output stays unspendable, in the kit's order: the host's picker selects by position in
/// `allCases`.
public enum BitcoinLockTimeInterval: CaseIterable, Equatable, Sendable {
    case hour, month, halfYear, year

    init(_ interval: HodlerPlugin.LockTimeInterval) {
        switch interval {
        case .hour: self = .hour
        case .month: self = .month
        case .halfYear: self = .halfYear
        case .year: self = .year
        }
    }

    var kit: HodlerPlugin.LockTimeInterval {
        switch self {
        case .hour: return .hour
        case .month: return .month
        case .halfYear: return .halfYear
        case .year: return .year
        }
    }

    public var title: String {
        switch self {
        case .hour: return "send.hodler_locktime_hour".localized
        case .month: return "send.hodler_locktime_month".localized
        case .halfYear: return "send.hodler_locktime_half_year".localized
        case .year: return "send.hodler_locktime_year".localized
        }
    }
}
