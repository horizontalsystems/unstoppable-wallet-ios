import Combine

final class BackupManualViewModel: RevealViewModel<RecoveryPhrase> {
    let account: Account

    @Published private(set) var hidden = true

    init(account: Account, secretExporter: any IAccountSecretExporter = Core.shared.secretExporter) {
        self.account = account

        super.init { try await secretExporter.recoveryPhrase(account: account) }
    }

    var words: [String] {
        value?.words ?? []
    }

    var passphrase: String? {
        value?.passphrase
    }

    var canVerify: Bool {
        !words.isEmpty
    }

    func toggleHidden() {
        guard value != nil else {
            retryIfFailed()
            return
        }

        hidden.toggle()
    }

    func copyPassphrase() {
        guard let passphrase else {
            return
        }

        CopyHelper.copyAndNotify(value: passphrase)
    }
}
