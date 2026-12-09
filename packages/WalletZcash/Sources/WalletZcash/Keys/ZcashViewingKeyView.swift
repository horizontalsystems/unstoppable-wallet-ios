import SwiftUI
import WalletCore

struct ZcashViewingKeyView: View {
    @StateObject private var viewModel: ZcashViewingKeyViewModel

    init(accountType: AccountType) {
        _viewModel = StateObject(wrappedValue: ZcashViewingKeyViewModel(accountType: accountType))
    }

    var body: some View {
        KeyScreenScaffold(
            title: String(localized: "public_keys.zcash_viewing_key", bundle: .module),
            statPage: .zcashViewingKey,
            showsInfoButton: false,
            buttonIdentifier: TestTags.zcashViewingKeyCopy,
            buttonDisabled: viewModel.key.isEmpty,
            onButtonTap: { viewModel.copy() }
        ) {
            KeyCardView(text: viewModel.key)
                .accessibilityIdentifier(TestTags.zcashViewingKeyValue)
        }
    }
}
