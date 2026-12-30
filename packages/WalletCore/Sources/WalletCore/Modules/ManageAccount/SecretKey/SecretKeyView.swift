import SwiftUI

public struct SecretKeyView: View {
    @StateObject private var viewModel: SecretKeyViewModel

    init(kind: SecretKeyKind, account: Account) {
        self.init(title: kind.title, hint: kind.hint, statPage: kind.statPage, copyEvent: .copy(entity: kind.statEntity)) {
            try await kind.key(account: account)
        }
    }

    /// A secret key, hidden until tapped, with a copy button. `statPage` logs the toggle and, with `copyEvent`, the
    /// copy. `key` is read when the screen's state is first created, and again when the user retries after a failure; nil is
    /// a failure too.
    public init(title: String, hint: String, statPage: StatPage, copyEvent: StatEvent, key: @escaping @MainActor () async throws -> String?) {
        _viewModel = StateObject(wrappedValue: SecretKeyViewModel(title: title, hint: hint, statPage: statPage, copyEvent: copyEvent, key: key))
    }

    public var body: some View {
        KeyScreenScaffold(
            title: viewModel.title,
            statPage: viewModel.statPage,
            buttonDisabled: viewModel.key.isEmpty,
            onButtonTap: { viewModel.copy() }
        ) {
            VStack(spacing: .margin12) {
                AlertCardView(.init(text: "recovery_phrase.warning".localized(AppConfig.appName), type: .caution, style: .inline))

                KeyCardView(
                    text: viewModel.key,
                    hidden: viewModel.hidden,
                    hint: viewModel.hint,
                    onTap: { viewModel.toggleHidden() }
                )
            }
        }
    }
}
