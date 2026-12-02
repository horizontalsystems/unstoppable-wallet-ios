import SwiftUI

public struct SecretKeyView: View {
    @StateObject private var viewModel: SecretKeyViewModel

    init(kind: SecretKeyKind, accountType: AccountType) {
        self.init(title: kind.title, hint: kind.hint, statPage: kind.statPage, copyEvent: .copy(entity: kind.statEntity)) {
            kind.key(accountType: accountType)
        }
    }

    /// A secret key, hidden until tapped, with a copy button. `statPage` logs the toggle and, with `copyEvent`, the
    /// copy. `key` is derived once, when the screen's state is first created; nil shows an empty key.
    public init(title: String, hint: String, statPage: StatPage, copyEvent: StatEvent, key: @escaping () -> String?) {
        _viewModel = StateObject(wrappedValue: SecretKeyViewModel(title: title, hint: hint, statPage: statPage, copyEvent: copyEvent, key: key() ?? ""))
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
