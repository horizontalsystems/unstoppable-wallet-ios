import SwiftUI
import WalletCore
import WalletThorChain

/// Node and amount entry for a bond or an unbond.
struct ThorChainBondFormView: View {
    @StateObject private var viewModel: ThorChainBondFormViewModel
    @Binding private var path: NavigationPath

    private let service: ThorChainBondService

    @State private var visible = false
    @FocusState private var focusedField: ThorChainBondAmountView.Field?

    init(service: ThorChainBondService, action: ThorChainBondAction, nodeAddress: String?, amount: Decimal?, path: Binding<NavigationPath>) {
        _viewModel = StateObject(
            wrappedValue: ThorChainBondFormViewModel(service: service, action: action, nodeAddress: nodeAddress, amount: amount)
        )
        self.service = service
        _path = path
    }

    var body: some View {
        ThemeView {
            BottomGradientWrapper {
                ScrollView {
                    VStack(spacing: 0) {
                        ThorChainBondAmountView(
                            input: viewModel.input,
                            token: viewModel.token,
                            availableBalance: viewModel.state.availableBalance,
                            focusedField: $focusedField,
                            identifiers: .init(
                                percent: TestTags.thorchainBondFormPercent,
                                max: TestTags.thorchainBondFormPercent(100),
                                clear: TestTags.thorchainBondFormClear
                            ),
                            amountIdentifier: TestTags.thorchainBondFormAmountInput,
                            fiatIdentifier: TestTags.thorchainBondFormFiatInput
                        )

                        nodeRows()

                        if let errorText = viewModel.errorText {
                            AlertCardView(.init(text: errorText, type: .critical, style: .inline))
                                .accessibilityIdentifier(TestTags.thorchainBondFormError)
                                .padding(EdgeInsets(top: .margin16, leading: .margin16, bottom: 0, trailing: .margin16))
                        }

                        if viewModel.canRetry {
                            ThemeButton(text: "button.retry".localized, style: .secondary, size: .small) {
                                viewModel.onRetry()
                            }
                            .accessibilityIdentifier(TestTags.thorchainBondFormRetry)
                            .padding(.top, .margin16)
                        }
                    }
                    .padding(.bottom, .margin32)
                }
                .scrollDismissesKeyboard(.interactively)
            } bottomContent: {
                ThemeButton(text: viewModel.nextTitle, spinner: viewModel.state.nodeLoading) {
                    focusedField = nil

                    if let confirmation = viewModel.confirmation() {
                        path.append(ThorChainBondRoute.confirmation(confirmation))
                    }
                }
                .disabled(!viewModel.state.canProceed)
                .accessibilityIdentifier(TestTags.thorchainBondFormNext)
            }
        }
        .navigationTitle(viewModel.action.title)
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

    @ViewBuilder private func nodeRows() -> some View {
        Cell(
            middle: {
                // in full: a shortened address cannot be checked against the one the operator gave
                MultiText(
                    eyebrow: "thorchain.bond.node".localized,
                    subtitle: ComponentText(text: viewModel.state.nodeAddress ?? "thorchain.bond.enter_node".localized, colorStyle: .primary)
                )
            },
            right: {
                if viewModel.nodeEditable {
                    Image.disclosureIcon
                }
            },
            action: viewModel.nodeEditable ? { openNodeAddress() } : nil
        )
        .accessibilityIdentifier(TestTags.thorchainBondFormNode)

        HorizontalDivider()

        if let node = viewModel.nodeViewItem {
            ThorChainBondInfoRow(
                title: "thorchain.bond.node.status".localized, value: node.status, valueIdentifier: TestTags.thorchainBondFormNodeStatus
            )
            ThorChainBondInfoRow(
                title: "thorchain.bond.node.operator_fee".localized, value: node.operatorFee,
                valueIdentifier: TestTags.thorchainBondFormOperatorFee
            )
        }
    }

    private func openNodeAddress() {
        focusedField = nil

        Coordinator.shared.present { isPresented in
            ThorChainNodeAddressView(service: service, nodeAddress: viewModel.state.nodeAddress, isPresented: isPresented) {
                viewModel.set(nodeAddress: $0)
            }
        }
    }
}
