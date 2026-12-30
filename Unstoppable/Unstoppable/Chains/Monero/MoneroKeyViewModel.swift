import Combine
import WalletCore
import WalletMonero

final class MoneroKeyViewModel: RevealViewModel<MoneroKeyPair> {
    let mode: Mode

    @Published private(set) var keyType: KeyType = .spend
    @Published private(set) var hidden = true

    init(mode: Mode, keys: @escaping @MainActor () async throws -> MoneroKeyPair?) {
        self.mode = mode

        super.init(read: keys)
    }

    var key: String {
        switch keyType {
        case .spend: return value?.spendKey ?? ""
        case .view: return value?.viewKey ?? ""
        }
    }

    var showingPrivateKeys: Bool {
        mode == .privateKeys
    }

    var title: String {
        showingPrivateKeys ? "monero_private_key.title".localized : "monero_public_key.title".localized
    }

    var statPage: StatPage {
        showingPrivateKeys ? .moneroPrivateKeys : .moneroPublicKeys
    }

    var keyTypeViewItems: [AlertViewItem] {
        KeyType.allCases.map { _keyType in
            AlertViewItem(
                text: _keyType.title,
                selected: keyType == _keyType
            )
        }
    }

    func onSelectKeyType(index: Int) {
        keyType = KeyType.allCases[index]
        hidden = true
        stat(page: statPage, event: .selectMoneroKeyType)
    }

    func onTapKey() {
        guard value != nil else {
            retryIfFailed()
            return
        }

        guard showingPrivateKeys else {
            return
        }

        hidden.toggle()
        stat(page: statPage, event: .toggleHidden)
    }

    func copy() {
        let statPage = statPage

        if showingPrivateKeys {
            Coordinator.shared.presentCopyConfirmation(value: key) {
                stat(page: statPage, event: .copyMoneroKey)
            }
        } else {
            CopyHelper.copyAndNotify(value: key)
            stat(page: statPage, event: .copyMoneroKey)
        }
    }
}

extension MoneroKeyViewModel {
    enum Mode {
        case privateKeys, publicKeys
    }

    enum KeyType: String, CaseIterable {
        case spend, view

        var title: String {
            switch self {
            case .spend: return "Spend"
            case .view: return "View"
            }
        }
    }
}
