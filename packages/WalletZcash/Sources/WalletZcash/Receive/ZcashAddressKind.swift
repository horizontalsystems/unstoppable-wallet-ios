import Combine
import WalletCore

/// The address types a Zcash wallet receives on.
public enum ZcashAddressKind: Hashable, Sendable {
    case shielded
    case transparent
    /// The account's post-quantum transparent address: public on the blockchain, like the transparent one.
    case postQuantum

    /// The name of the address type, in the package's words.
    public var title: String {
        addressType.title
    }

    var addressType: ZcashReceiveAddressType {
        switch self {
        case .shielded: return .shielded
        case .transparent: return .transparent
        case .postQuantum: return .postQuantum
        }
    }

    /// The kinds the Receive screen offers: the post-quantum one comes last and only for an account that has one.
    public static func offered(includesPostQuantum: Bool) -> [ZcashAddressKind] {
        ZcashReceiveAddressType.offered(includesPostQuantum: includesPostQuantum).map(ZcashAddressKind.init)
    }

    init(_ addressType: ZcashReceiveAddressType) {
        switch addressType {
        case .shielded: self = .shielded
        case .transparent: self = .transparent
        case .postQuantum: self = .postQuantum
        }
    }
}

/// Whether a wallet's Receive screen offers the post-quantum address. Bound to the wallet's adapter at the moment it
/// is made, and holds it weakly.
public final class ZcashReceiveAddressOffer {
    private weak var adapter: ZcashAdapter?

    init(adapter: ZcashAdapter?) {
        self.adapter = adapter
    }

    /// Emits whenever the wallet's ability to give an address may have changed, on any queue; never emits without a
    /// running adapter. The wallet answers about the post-quantum address only once it is prepared and knows the
    /// chain tip.
    public var readinessPublisher: AnyPublisher<Void, Never> {
        adapter?.addressReadinessPublisher.map { _ in () }.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()
    }

    /// False until the wallet is prepared, and without a running adapter.
    public func isPostQuantumAddressAvailable() async -> Bool {
        await adapter?.isPostQuantumAddressAvailable() ?? false
    }
}

public extension ZcashPlugin {
    /// False only for a viewing key without the transparent component.
    func hasTransparentAddress(accountType: AccountType) -> Bool {
        ZcashAdapter.hasTransparentAddress(accountType: accountType)
    }

    /// The view model of the wallet's receive screen for one address type. A shielded screen asks for a fresh address.
    func receiveAddressViewModel(wallet: Wallet, kind: ZcashAddressKind) -> BaseReceiveAddressViewModel {
        BaseReceiveAddressViewModel(
            service: ZCashReceiveAddressService(wallet: wallet, addressType: kind.addressType),
            viewItemFactory: ZCashReceiveAddressViewItemFactory(addressType: kind.addressType)
        )
    }

    /// Whether the wallet's Receive screen offers the post-quantum address, bound to the wallet's current adapter.
    func receiveAddressOffer(wallet: Wallet) -> ZcashReceiveAddressOffer {
        ZcashReceiveAddressOffer(adapter: adapterManager.adapter(for: wallet) as? ZcashAdapter)
    }
}
