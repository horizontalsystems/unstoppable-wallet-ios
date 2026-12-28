import SwiftUI
import WalletCore
import WalletThorChain

/// The bond the user intends to make with a node, sent to its operator as a whitelist request.
struct ThorChainWhitelistRequestView: View {
    @StateObject private var viewModel: ThorChainWhitelistRequestViewModel
    @Binding private var path: NavigationPath

    @State private var visible = false
    @FocusState private var focusedField: ThorChainBondAmountView.Field?

    init(service: ThorChainBondService, nodeAddress: String, path: Binding<NavigationPath>) {
        _viewModel = StateObject(wrappedValue: ThorChainWhitelistRequestViewModel(service: service, nodeAddress: nodeAddress))
        _path = path
    }

    var body: some View {
        ThemeView {
            ThorChainBondLoadView(
                state: viewModel.loadState,
                errorText: "thorchain.bond.node.error".localized,
                retryIdentifier: TestTags.thorchainWhitelistRequestRetry,
                onRetry: { viewModel.onRetry() }
            ) {
                BottomGradientWrapper {
                    ScrollView {
                        form()
                            .padding(.bottom, .margin32)
                    }
                    .scrollDismissesKeyboard(.interactively)
                } bottomContent: {
                    ThemeButton(text: viewModel.nextTitle) {
                        focusedField = nil

                        if let confirmation = viewModel.confirmation() {
                            path.append(ThorChainBondRoute.confirmation(confirmation))
                        }
                    }
                    .disabled(!viewModel.canProceed)
                    .accessibilityIdentifier(TestTags.thorchainWhitelistRequestNext)
                }
            }
        }
        .navigationTitle("thorchain.bond.request.title".localized)
        .onAppear {
            visible = true
            viewModel.onShown()
        }
        .onDisappear {
            visible = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            if visible {
                viewModel.onShown()
            }
        }
    }

    private func form() -> some View {
        VStack(spacing: 0) {
            ThorChainBondNote(text: "thorchain.bond.request.description".localized(viewModel.nodeName))

            ThorChainBondAmountView(
                input: viewModel.input,
                token: viewModel.token,
                availableBalance: viewModel.state.availableBalance,
                percentBase: viewModel.state.maxBond,
                focusedField: $focusedField,
                identifiers: .init(
                    percent: TestTags.thorchainWhitelistRequestPercent,
                    max: TestTags.thorchainWhitelistRequestPercent(100),
                    clear: TestTags.thorchainWhitelistRequestClear
                ),
                amountIdentifier: TestTags.thorchainWhitelistRequestAmountInput,
                fiatIdentifier: TestTags.thorchainWhitelistRequestFiatInput
            )

            Cell(
                middle: {
                    MiddleTextIcon(text: "thorchain.bond.node.min_bond".localized)
                },
                right: {
                    RightTextIcon(text: ComponentText(text: viewModel.state.minBond, colorStyle: .primary))
                },
                action: {
                    focusedField = nil
                    viewModel.setMinimum()
                }
            )
            .accessibilityIdentifier(TestTags.thorchainWhitelistRequestMinBond)

            HorizontalDivider()

            if let errorText = viewModel.errorText {
                card(text: errorText, type: .critical, identifier: TestTags.thorchainWhitelistRequestError)
            } else if viewModel.state.exceedsBalance {
                card(
                    text: "thorchain.bond.request.exceeds_balance".localized, type: .caution, identifier: TestTags.thorchainWhitelistRequestWarning
                )
            }

            ThorChainBondNote(text: "thorchain.bond.request.cost".localized(viewModel.state.requestCost))
        }
    }

    private func card(text: String, type: AlertCardView.CardType, identifier: String) -> some View {
        AlertCardView(.init(text: text, type: type, style: .inline))
            .accessibilityIdentifier(identifier)
            .padding(EdgeInsets(top: .margin16, leading: .margin16, bottom: 0, trailing: .margin16))
    }
}
