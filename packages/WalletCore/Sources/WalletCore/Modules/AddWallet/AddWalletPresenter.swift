import Combine
import SwiftUI

/// Presents the New Wallet / Import Wallet bottom sheet and then the chosen create / import flow as a modal sheet.
/// Shared by every entry point; each screen owns its own instance.
@MainActor
class AddWalletPresenter: ObservableObject {
    private let passkeyManager = PasskeyManager(domain: AppConfig.passkeyDomain)
    private let completedSubject = PassthroughSubject<Void, Never>()

    /// Fires when a flow added a wallet; closing a flow without adding one does not fire it.
    let completedPublisher: AnyPublisher<Void, Never>

    private var sheetPresented = false
    private var flowPresented = false
    private var passkeyTask: Task<Void, Never>?

    init() {
        completedPublisher = completedSubject.eraseToAnyPublisher()
    }

    func showCreateSheet() {
        showSheet(title: "add_wallet.create.title".localized, groups: [Self.createOptions])
    }

    func showImportSheet() {
        showSheet(title: "add_wallet.import.title".localized, groups: [Self.importOptions, Self.watchOptions])
    }

    private var isIdle: Bool {
        !flowPresented && passkeyTask == nil
    }

    private func showSheet(title: String, groups: [[Option]]) {
        guard !sheetPresented, isIdle else {
            return
        }

        sheetPresented = true

        Coordinator.shared.present(type: .bottomSheet) { [weak self] isPresented in
            AddWalletSheetView(title: title, groups: groups, isPresented: isPresented) { option in
                self?.select(option, isPresented: isPresented)
            }
        } onDismiss: { [weak self] in
            self?.sheetPresented = false
        }
    }

    private func select(_ option: Option, isPresented: Binding<Bool>) {
        guard sheetPresented, isIdle else {
            return
        }

        sheetPresented = false
        isPresented.wrappedValue = false

        if case .restore(.passkey) = option {
            loginPasskey()
        } else if let flow = option.flow {
            present(flow: flow)
            option.sendOpenStat()
        }
    }

    /// Dismissing the bottom sheet removes its route synchronously and `Coordinator.present` appends the new route
    /// on the next main-queue turn, so the modal takes the level the bottom sheet freed.
    private func present(flow: Flow) {
        guard isIdle else {
            return
        }

        flowPresented = true

        Coordinator.shared.present { [weak self] isPresented in
            ThemeNavigationStack {
                AddWalletFlowView(flow: flow, isPresented: isPresented) {
                    self?.completedSubject.send()
                }
            }
        } onDismiss: { [weak self] in
            self?.flowPresented = false
        }
    }

    private func loginPasskey() {
        guard passkeyTask == nil else {
            return
        }

        passkeyTask = Task { [weak self, passkeyManager] in
            let result: Result<PasskeyLogin, Error>

            do {
                let passkey = try await passkeyManager.login()

                result = .success(
                    PasskeyLogin(
                        accountName: passkey.name,
                        accountType: .mnemonic(words: passkey.mnemonic, salt: "", bip39Compliant: true)
                    )
                )
            } catch {
                result = .failure(error)
            }

            guard let self else {
                return
            }

            passkeyTask = nil

            switch result {
            case let .success(login):
                present(flow: .restoreCoins(login))
            case let .failure(error):
                if case PasskeyManager.PasskeyError.userCanceled = error {
                    return
                }

                HudHelper.instance.show(banner: .error(string: error.smartDescription))
            }
        }
    }
}

extension AddWalletPresenter {
    enum Option {
        case createPasskey
        case createStandard
        case restore(RestoreType)
        case watch

        var title: String {
            switch self {
            case .createPasskey: return "add_wallet.create.passkey".localized
            case .createStandard: return "add_wallet.create.standard".localized
            case let .restore(type): return type.title
            case .watch: return "add_wallet.import.watch".localized
            }
        }

        var description: String {
            switch self {
            case .createPasskey: return "add_wallet.create.passkey.description".localized
            case .createStandard: return "add_wallet.create.standard.description".localized
            case let .restore(type): return type.description
            case .watch: return "add_wallet.import.watch.description".localized
            }
        }

        var icon: String {
            switch self {
            case .createPasskey: return "face_id"
            case .createStandard: return "list"
            case let .restore(type): return type.icon
            case .watch: return "eye_on"
            }
        }

        var accessibilityIdentifier: String {
            switch self {
            case .createPasskey: return TestTags.createTypePasskey
            case .createStandard: return TestTags.createTypeStandard
            case let .restore(type): return type.accessibilityIdentifier
            case .watch: return TestTags.onboardingWatchWallet
            }
        }

        /// `nil` for `.restore(.passkey)`: the presenter matches that case explicitly and runs a passkey login,
        /// which opens `.restoreCoins` on success.
        var flow: Flow? {
            switch self {
            case .createPasskey: return .createPasskey
            case .createStandard: return .createStandard
            case .restore(.recoveryPhrase): return .restoreMnemonic
            case .restore(.privateKey): return .restorePrivateKey
            case .restore(.backup): return .restoreBackup
            case .restore(.passkey): return nil
            case .watch: return .watch
            }
        }

        func sendOpenStat() {
            switch self {
            case .restore(.recoveryPhrase), .restore(.privateKey):
                stat(page: .importWallet, event: .open(page: .importWalletFromKey))
            case .watch:
                stat(page: .addWallet, event: .open(page: .watchWallet))
            case .createPasskey, .createStandard, .restore(.passkey), .restore(.backup):
                break
            }
        }
    }

    enum Flow {
        case createStandard
        case createPasskey
        case restoreMnemonic
        case restorePrivateKey
        case restoreCoins(PasskeyLogin)
        case restoreBackup
        case watch
    }

    struct PasskeyLogin {
        let accountName: String
        let accountType: AccountType
    }

    private static let createOptions: [Option] = [.createPasskey, .createStandard]
    private static let importOptions: [Option] = [.restore(.passkey), .restore(.recoveryPhrase), .restore(.privateKey), .restore(.backup)]
    private static let watchOptions: [Option] = [.watch]
}
