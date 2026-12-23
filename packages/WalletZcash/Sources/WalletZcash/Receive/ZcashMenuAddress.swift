import Combine
import Foundation
import WalletCore

/// The shielded address the balance list's menu copies: generated once per adapter, nil until it is ready. Main
/// thread only.
public final class ZcashMenuAddress: ObservableObject {
    @Published public private(set) var address: String?

    private let isLive: () -> Bool
    private var cancellable: AnyCancellable?

    /// `source` publishes on the main queue.
    init(source: ZcashShieldedAddress, isLive: @escaping () -> Bool) {
        self.isLive = isLive

        // `$state` gives the current value at once
        cancellable = source.$state.sink { [weak self] state in
            self?.address = state.data
        }
    }

    /// True when `address` is still the one to copy: it equals the current value and the adapter it was generated
    /// for is alive on the network the app uses now.
    public func isCurrent(_ address: String) -> Bool {
        address == self.address && isLive()
    }
}

public extension ZcashPlugin {
    /// nil unless `adapter` is a Zcash adapter. Main thread.
    func menuAddress(adapter: IAdapter) -> ZcashMenuAddress? {
        (adapter as? ZcashAdapter)?.menuAddressModel
    }
}
