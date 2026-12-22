import Combine
import Foundation
import WalletCore

class ZcashReceiveAddressSelectViewModel: ObservableObject {
    @Published private(set) var viewItems = ZcashReceiveAddressSelectViewModel.viewItems(includesPostQuantum: false)

    private weak var adapter: ZcashAdapter?
    private var cancellables = Set<AnyCancellable>()
    private var task: Task<Void, Never>?

    init(adapter: ZcashAdapter?) {
        self.adapter = adapter

        // The wallet answers about the post-quantum address only once it is prepared and knows the chain tip
        adapter?.addressReadinessPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
    }

    deinit {
        task?.cancel()
    }

    private func sync() {
        task?.cancel()
        task = Task { @MainActor [weak self, weak adapter] in
            let includesPostQuantum = await adapter?.isPostQuantumAddressAvailable() ?? false
            guard !Task.isCancelled, let self else { return }
            let viewItems = Self.viewItems(includesPostQuantum: includesPostQuantum)
            if viewItems != self.viewItems {
                self.viewItems = viewItems
            }
        }
    }

    static func viewItems(includesPostQuantum: Bool) -> [ViewItem] {
        ZcashReceiveAddressType.offered(includesPostQuantum: includesPostQuantum).map {
            ViewItem(title: $0.title, description: $0.description, addressType: $0)
        }
    }
}

extension ZcashReceiveAddressSelectViewModel {
    struct ViewItem: Hashable, Identifiable {
        var id: ZcashReceiveAddressType {
            addressType
        }

        let title: String
        let description: String
        let addressType: ZcashReceiveAddressType
    }
}
