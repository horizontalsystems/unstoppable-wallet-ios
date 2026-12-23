import Combine
import Foundation
import WalletCore
import WalletZcash

@MainActor
final class ZcashReceiveAddressSelectViewModel: ObservableObject {
    @Published private(set) var viewItems = ZcashReceiveAddressSelectViewModel.viewItems(includesPostQuantum: false)

    private let offer: ZcashReceiveAddressOffer?
    private var cancellables = Set<AnyCancellable>()
    private var task: Task<Void, Never>?

    init(offer: ZcashReceiveAddressOffer?) {
        self.offer = offer

        // The wallet answers about the post-quantum address only once it is prepared and knows the chain tip
        offer?.readinessPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
    }

    deinit {
        task?.cancel()
    }

    private func sync() {
        task?.cancel()
        task = Task { @MainActor [weak self, offer] in
            let includesPostQuantum = await offer?.isPostQuantumAddressAvailable() ?? false
            guard !Task.isCancelled, let self else { return }
            let viewItems = Self.viewItems(includesPostQuantum: includesPostQuantum)
            if viewItems != self.viewItems {
                self.viewItems = viewItems
            }
        }
    }

    nonisolated static func viewItems(includesPostQuantum: Bool) -> [ViewItem] {
        ZcashAddressKind.offered(includesPostQuantum: includesPostQuantum).map {
            ViewItem(title: $0.title, description: $0.description, kind: $0)
        }
    }
}

extension ZcashReceiveAddressSelectViewModel {
    struct ViewItem: Hashable, Identifiable {
        var id: ZcashAddressKind {
            kind
        }

        let title: String
        let description: String
        let kind: ZcashAddressKind
    }
}

extension ZcashAddressKind {
    /// What the address type is for, on the Receive screen's address list.
    var description: String {
        switch self {
        case .shielded: return "deposit.address_type.unified.description".localized
        case .transparent: return "deposit.address_type.transparent.description".localized
        case .postQuantum: return "deposit.address_type.pq_transparent.description".localized
        }
    }

    /// The name of the address type's row on the Receive screen's address list.
    var identifier: String {
        switch self {
        case .shielded: return TestTags.zcashReceiveAddressSelectShielded
        case .transparent: return TestTags.zcashReceiveAddressSelectTransparent
        case .postQuantum: return TestTags.zcashReceiveAddressSelectPqTransparent
        }
    }
}
