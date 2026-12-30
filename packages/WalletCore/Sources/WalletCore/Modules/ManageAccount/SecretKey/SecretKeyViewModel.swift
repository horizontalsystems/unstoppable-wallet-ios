import Combine

final class SecretKeyViewModel: RevealViewModel<String> {
    let title: String
    let statPage: StatPage
    private let keyHint: String
    private let copyEvent: StatEvent

    @Published private(set) var hidden = true

    init(title: String, hint: String, statPage: StatPage, copyEvent: StatEvent, key: @escaping @MainActor () async throws -> String?) {
        self.title = title
        self.statPage = statPage
        self.copyEvent = copyEvent
        keyHint = hint

        super.init(read: key)
    }

    var key: String {
        value ?? ""
    }

    var hint: String {
        cardHint(default: keyHint)
    }

    func toggleHidden() {
        guard value != nil else {
            retryIfFailed()
            return
        }

        hidden.toggle()
        stat(page: statPage, event: .toggleHidden)
    }

    func copy() {
        let statPage = statPage
        let copyEvent = copyEvent

        Coordinator.shared.presentCopyConfirmation(value: key) {
            stat(page: statPage, event: copyEvent)
        }
    }
}
