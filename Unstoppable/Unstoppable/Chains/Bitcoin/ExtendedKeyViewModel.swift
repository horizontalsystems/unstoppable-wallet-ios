import Combine
import WalletBitcoin
import WalletCore

class ExtendedKeyViewModel: ObservableObject {
    private let service: BitcoinExtendedKeyService

    @Published private(set) var viewItem: ViewItem = .empty
    @Published private(set) var keyHidden = false

    init(service: BitcoinExtendedKeyService) {
        self.service = service

        sync()
    }

    private func sync() {
        viewItem = ViewItem(
            derivation: service.derivation.rawValue.uppercased(),
            derivationSwitchable: service.derivationSwitchable,
            blockchain: service.blockchain.map(\.title),
            blockchainSwitchable: service.blockchainSwitchable,
            account: service.account.map { "\($0)" },
            key: service.key ?? "",
            keyIsPrivate: service.keyIsPrivate
        )
        keyHidden = service.keyIsPrivate
    }
}

extension ExtendedKeyViewModel {
    var title: String {
        switch service.mode {
        case .bip32RootKey: return "extended_key.bip32_root_key".localized
        case .accountExtendedPrivateKey: return "extended_key.account_extended_private_key".localized
        case .accountExtendedPublicKey: return "extended_key.account_extended_public_key".localized
        }
    }

    var derivationViewItems: [AlertViewItem] {
        MnemonicDerivation.allCases.map { derivation in
            AlertViewItem(
                text: derivation.rawValue.uppercased(),
                selected: service.derivation == derivation
            )
        }
    }

    var blockchainViewItems: [AlertViewItem] {
        service.supportedBlockchains.map { blockchain in
            AlertViewItem(
                text: blockchain.title,
                selected: service.blockchain == blockchain
            )
        }
    }

    var accountViewItems: [AlertViewItem] {
        Range<Int>(0 ... 5).map { account in
            AlertViewItem(
                text: "\(account)",
                selected: service.account == account
            )
        }
    }

    var statPage: StatPage {
        switch service.mode {
        case .bip32RootKey: return .bip32RootKey
        case .accountExtendedPrivateKey: return .accountExtendedPrivateKey
        case .accountExtendedPublicKey: return .accountExtendedPublicKey
        }
    }

    func onSelectDerivation(index: Int) {
        service.set(derivation: MnemonicDerivation.allCases[index])
        sync()
        stat(page: statPage, event: .select(entity: .derivation))
    }

    func onSelectBlockchain(index: Int) {
        service.set(blockchain: service.supportedBlockchains[index])
        sync()
        stat(page: statPage, event: .select(entity: .blockchain))
    }

    func onSelectAccount(index: Int) {
        service.set(account: index)
        sync()
        stat(page: statPage, event: .select(entity: .account))
    }

    func toggleKeyHidden() {
        keyHidden.toggle()
        stat(page: statPage, event: .toggleHidden)
    }

    func copy() {
        let statPage = statPage

        if viewItem.keyIsPrivate {
            Coordinator.shared.presentCopyConfirmation(value: viewItem.key) {
                stat(page: statPage, event: .copy(entity: .key))
            }
        } else {
            CopyHelper.copyAndNotify(value: viewItem.key)
            stat(page: statPage, event: .copy(entity: .key))
        }
    }
}

extension ExtendedKeyViewModel {
    struct ViewItem {
        let derivation: String
        let derivationSwitchable: Bool
        let blockchain: String?
        let blockchainSwitchable: Bool
        let account: String?
        let key: String
        let keyIsPrivate: Bool

        static var empty: ViewItem {
            ViewItem(derivation: "", derivationSwitchable: false, blockchain: nil, blockchainSwitchable: false, account: nil, key: "", keyIsPrivate: false)
        }
    }
}
