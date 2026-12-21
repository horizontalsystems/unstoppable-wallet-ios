import Combine
import HdWalletKit
import MarketKit

class CreateAccountViewModel: ObservableObject {
    private static let defaultWordCount: Mnemonic.WordCount = .twelve

    private let accountFactory = Core.shared.accountFactory
    private let accountManager = Core.shared.accountManager
    private let walletManager = Core.shared.walletManager
    private let marketKit = Core.shared.marketKit
    private let predefinedBlockchainService = Core.shared.predefinedBlockchainService
    private let passkeyManager = PasskeyManager(domain: AppConfig.passkeyDomain)

    let walletType: WalletType

    @Published var name: String {
        didSet {
            createEnabled = !resolvedName.isEmpty
        }
    }

    @Published var advanced = false
    @Published var wordCount: Mnemonic.WordCount = CreateAccountViewModel.defaultWordCount

    @Published var passphrase = ""
    @Published var passphraseConfirmation = ""

    @Published var createEnabled = true

    init(walletType: WalletType) {
        self.walletType = walletType
        name = accountFactory.nextAccountName
    }

    // TODO: make the bitcoin derivation follow the account type
    /// Wallets a newly created account starts with, by phrase or by passkey; the same list as Android
    static var defaultTokenQueries: [TokenQuery] {
        ProductDefaults.current.newAccountTokenQueries
    }

    private func activateDefaultWallets(account: Account) throws {
        var wallets = [Wallet]()

        for token in try marketKit.tokens(queries: Self.defaultTokenQueries) {
            predefinedBlockchainService.prepareNew(account: account, blockchainType: token.blockchainType)
            wallets.append(Wallet(token: token, account: account))
        }

        walletManager.save(wallets: wallets)
    }

    private var resolvedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // TODO: extract this inline account creation into a `CreateMnemonicAccountService`
    // (parallel to stable's `CreatePasskeyAccountService` — same persist tail: accountFactory.account →
    // accountManager.save → activateDefaultWallets → set(lastCreated) → stat; only the secret/type differ).
    // Longer term: make account creation pluggable via an `IAccountCreator` registry that each app
    // registers into (unstoppable: mnemonic + passkey; stable: smartAccount; a CEX app: email+password),
    // and drive the "Add wallet" / restore screen from the registry instead of the hardcoded `WalletType`.
    @MainActor
    private func createAccount(words: [String], salt: String, name: String, isPasskey: Bool, statPage: StatPage) throws -> Account {
        let accountType: AccountType = .mnemonic(words: words, salt: salt, bip39Compliant: true)

        let account = accountFactory.account(
            type: accountType,
            origin: .created,
            backedUp: isPasskey,
            fileBackedUp: false,
            name: name
        )

        try accountManager.persist(account: account)

        try? activateDefaultWallets(account: account)

        accountManager.set(lastCreatedAccount: account)

        stat(page: statPage, event: .createWallet(walletType: accountType.statDescription))

        return account
    }
}

extension CreateAccountViewModel {
    func refreshName() {
        name = accountFactory.generatedAccountName
    }

    @MainActor
    func createAccount() throws -> Account {
        let salt: String
        if advanced, !passphrase.isEmpty || !passphraseConfirmation.isEmpty {
            guard !passphrase.isEmpty else {
                throw CreateError.emptyPassphrase
            }

            guard passphrase == passphraseConfirmation else {
                throw CreateError.invalidConfirmation
            }

            salt = passphrase
        } else {
            salt = ""
        }

        let wordCount = advanced ? wordCount : Self.defaultWordCount
        let words = try Mnemonic.generate(wordCount: wordCount, language: .english)

        return try createAccount(words: words, salt: salt, name: resolvedName, isPasskey: false, statPage: advanced ? .newWalletAdvanced : .newWallet)
    }

    @MainActor
    func createPasskeyAccount() async throws -> Account {
        let name = resolvedName
        let level = accountManager.currentLevel
        let credentialID = try await passkeyManager.create(name: name)
        let passkey = try await passkeyManager.loginWith(credentialID: credentialID)

        guard accountManager.currentLevel == level else { throw CreateError.levelChanged }
        return try createAccount(words: passkey.mnemonic, salt: "", name: name, isPasskey: true, statPage: .newWalletPasskey)
    }
}

extension CreateAccountViewModel {
    enum WalletType {
        case regular
        case passkey
    }

    enum CreateError: Error {
        case levelChanged
        case emptyPassphrase
        case invalidConfirmation
    }
}
