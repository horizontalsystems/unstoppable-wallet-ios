import Foundation

public extension DepositAddress {
    /// The address of an adapter that has none yet: the host words it ("n/a").
    static var unavailable: DepositAddress {
        DepositAddress("n/a".localized)
    }
}
