import Combine

final class RecoveryPhraseViewModel: RevealViewModel<RecoveryPhrase> {
    @Published private(set) var hidden = true

    init(account: Account, secretExporter: any IAccountSecretExporter = Core.shared.secretExporter) {
        super.init { try await secretExporter.recoveryPhrase(account: account) }
    }

    var words: [String] {
        value?.words ?? []
    }

    var passphrase: String? {
        value?.passphrase
    }

    func toggleHidden() {
        guard value != nil else {
            retryIfFailed()
            return
        }

        hidden.toggle()
        stat(page: .recoveryPhrase, event: .toggleHidden)
    }

    func copy() {
        Coordinator.shared.presentCopyConfirmation(value: words.joined(separator: " ")) {
            stat(page: .recoveryPhrase, event: .copy(entity: .recoveryPhrase))
        }
    }

    func copyPassphrase() {
        guard let passphrase else {
            return
        }

        CopyHelper.copyAndNotify(value: passphrase)
        stat(page: .recoveryPhrase, event: .copy(entity: .passphrase))
    }
}
