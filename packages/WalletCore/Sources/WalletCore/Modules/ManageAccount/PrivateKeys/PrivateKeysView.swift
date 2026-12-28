import SwiftUI

struct PrivateKeysView: View {
    private let viewModel: PrivateKeysViewModel

    init(account: Account) {
        viewModel = PrivateKeysViewModel(account: account)
    }

    var body: some View {
        ScrollableThemeView {
            VStack(spacing: .margin24) {
                if viewModel.showEvmPrivateKey {
                    option(title: "private_keys.evm_private_key".localized, description: "private_keys.evm_private_key.description".localized) {
                        SecretKeyView(kind: .evmPrivateKey, accountType: viewModel.accountType)
                            .onFirstAppear { stat(page: .privateKeys, event: .open(page: .evmPrivateKey)) }
                    }
                }

                if viewModel.showTronPrivateKey {
                    option(title: "private_keys.tron_private_key".localized, description: "private_keys.tron_private_key.description".localized) {
                        SecretKeyView(kind: .tronPrivateKey, accountType: viewModel.accountType)
                            .onFirstAppear { stat(page: .privateKeys, event: .open(page: .tronPrivateKey)) }
                    }
                }

                pluginOptions(items: viewModel.pluginItems)
                pluginOptions(items: viewModel.endPluginItems)
                pluginOptions(items: viewModel.lastPluginItems)
            }
            .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
        }
        .navigationTitle("private_keys.title".localized)
    }

    private func pluginOptions(items: [KeyScreenItem]) -> some View {
        ForEach(items, id: \.testTag) { item in
            option(title: item.title, description: item.description, identifier: item.testTag) {
                item.destination()
                    .onFirstAppear {
                        if let page = item.statPage {
                            stat(page: .privateKeys, event: .open(page: page))
                        }
                    }
            }
        }
    }

    private func option(title: String, description: String, identifier: String? = nil, @ViewBuilder destination: () -> some View) -> some View {
        ListSection(footer: description) {
            let link = NavigationLink(destination: destination) {
                Cell(
                    middle: { ThemeText(title, style: .headline2) },
                    right: { Image.disclosureIcon }
                )
            }
            .buttonStyle(CellButtonStyle())

            if let identifier {
                link.accessibilityIdentifier(identifier)
            } else {
                link
            }
        }
    }
}
