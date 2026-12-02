import Combine

class SecretKeyViewModel: ObservableObject {
    let title: String
    let hint: String
    let statPage: StatPage
    private let copyEvent: StatEvent
    let key: String

    @Published private(set) var hidden = true

    init(title: String, hint: String, statPage: StatPage, copyEvent: StatEvent, key: String) {
        self.title = title
        self.hint = hint
        self.statPage = statPage
        self.copyEvent = copyEvent
        self.key = key
    }

    func toggleHidden() {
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
