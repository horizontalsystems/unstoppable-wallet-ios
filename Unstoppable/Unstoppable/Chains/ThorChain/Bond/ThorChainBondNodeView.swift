import SwiftUI
import WalletCore
import WalletThorChain

/// A RUNEBond node's terms and state, and the step this wallet can take with it: ask the operator to add it, or bond.
struct ThorChainBondNodeView: View {
    @StateObject private var viewModel: ThorChainBondNodeViewModel
    @Binding private var path: NavigationPath

    @State private var visible = false

    init(service: ThorChainBondService, nodeAddress: String, path: Binding<NavigationPath>) {
        _viewModel = StateObject(wrappedValue: ThorChainBondNodeViewModel(service: service, nodeAddress: nodeAddress))
        _path = path
    }

    var body: some View {
        ThemeView {
            ThorChainBondLoadView(
                state: viewModel.loadState,
                errorText: "thorchain.bond.node.error".localized,
                retryIdentifier: TestTags.thorchainBondNodeRetry,
                onRetry: { viewModel.onRetry() }
            ) {
                if let viewItem = viewModel.viewItem {
                    content(viewItem: viewItem)
                }
            }
        }
        .navigationTitle(title)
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

    private var title: String {
        viewModel.viewItem.map { $0.name ?? viewModel.nodeAddress.shortened } ?? "thorchain.bond.node".localized
    }

    @ViewBuilder private func content(viewItem: ThorChainBondNodeViewModel.ViewItem) -> some View {
        if let action = viewItem.action {
            BottomGradientWrapper {
                details(viewItem: viewItem)
            } bottomContent: {
                button(action: action)
            }
        } else {
            details(viewItem: viewItem)
        }
    }

    @ViewBuilder private func button(action: ThorChainBondNodeViewModel.Action) -> some View {
        switch action {
        case let .bond(amount):
            ThemeButton(text: ThorChainBondAction.bond.title) {
                path.append(ThorChainBondRoute.form(action: .bond, nodeAddress: viewModel.nodeAddress, amount: amount))
            }
            .accessibilityIdentifier(TestTags.thorchainBondNodeBond)
        case .requestPending:
            ThemeButton(text: "thorchain.bond.request_pending".localized) {}
                .disabled(true)
                .accessibilityIdentifier(TestTags.thorchainBondNodeRequestPending)
        case .requestWhitelist:
            ThemeButton(text: "thorchain.bond.request_whitelist".localized) {
                path.append(ThorChainBondRoute.whitelistRequest(nodeAddress: viewModel.nodeAddress))
            }
            .accessibilityIdentifier(TestTags.thorchainBondNodeRequest)
        }
    }

    private func details(viewItem: ThorChainBondNodeViewModel.ViewItem) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                header(viewItem: viewItem)
                HorizontalDivider()

                if let description = viewItem.description {
                    ThorChainBondNote(text: description)
                    HorizontalDivider()
                }

                ThorChainBondInfoRow(
                    title: "thorchain.bond.node.status".localized, value: viewItem.status, valueIdentifier: TestTags.thorchainBondNodeStatus
                )
                ThorChainBondInfoRow(
                    title: "thorchain.bond.node.operator_fee".localized, value: viewItem.operatorFee,
                    valueIdentifier: TestTags.thorchainBondNodeOperatorFee
                )
                ThorChainBondInfoRow(
                    title: "thorchain.bond.node.min_bond".localized, value: viewItem.minBond, valueIdentifier: TestTags.thorchainBondNodeMinBond
                )
                ThorChainBondInfoRow(
                    title: "thorchain.bond.node.total_bond".localized, value: viewItem.totalBond, valueIdentifier: TestTags.thorchainBondNodeTotalBond
                )

                if let targetTotalBond = viewItem.targetTotalBond {
                    ThorChainBondInfoRow(
                        title: "thorchain.bond.node.target_bond".localized, value: targetTotalBond,
                        valueIdentifier: TestTags.thorchainBondNodeTargetBond
                    )
                }

                if let profileUrl = viewItem.profileUrl {
                    Cell(
                        middle: {
                            MiddleTextIcon(text: "thorchain.bond.node.profile".localized)
                        },
                        right: {
                            Image.disclosureIcon
                        },
                        action: {
                            Coordinator.shared.present(url: profileUrl)
                        }
                    )
                    .accessibilityIdentifier(TestTags.thorchainBondNodeProfile)

                    HorizontalDivider()
                }

                AlertCardView(.init(text: "thorchain.bond.node.exit_caution".localized, type: .caution, style: .inline))
                    .padding(EdgeInsets(top: .margin16, leading: .margin16, bottom: 0, trailing: .margin16))

                ThorChainBondNote(text: "thorchain.bond.node.listing_note".localized)
            }
            .padding(.bottom, .margin32)
        }
    }

    private func header(viewItem: ThorChainBondNodeViewModel.ViewItem) -> some View {
        Cell(
            left: {
                IconView(url: viewItem.logoUrl, placeholderImage: "placeholder_circle", size: .iconSize32)
            },
            middle: {
                // the address in full: it identifies the node, and is what the user compares with the operator's own pages
                MultiText(title: viewItem.name ?? "thorchain.bond.node".localized, subtitle: viewModel.nodeAddress)
            },
            right: {
                IconButton(icon: "copy", style: .secondary, size: .small) {
                    CopyHelper.copyAndNotify(value: viewModel.nodeAddress)
                }
                .accessibilityIdentifier(TestTags.thorchainBondNodeCopyAddress)
            }
        )
    }
}
