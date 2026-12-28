import SwiftUI
import WalletCore
import WalletThorChain

/// The wallet's bonded RUNE, per node, and the way into bonding and unbonding.
struct ThorChainBondsView: View {
    @StateObject private var viewModel: ThorChainBondsViewModel
    @Binding private var isPresented: Bool

    private let service: ThorChainBondService

    @State private var path = NavigationPath()
    @State private var visible = false

    init(service: ThorChainBondService, isPresented: Binding<Bool>) {
        _viewModel = StateObject(wrappedValue: ThorChainBondsViewModel(service: service))
        self.service = service
        _isPresented = isPresented
    }

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ThemeView {
                BottomGradientWrapper {
                    list()
                } bottomContent: {
                    buttons()
                }
            }
            .navigationTitle("thorchain.bond.title".localized)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: { isPresented = false }) {
                        Image("close")
                    }
                    .accessibilityIdentifier(TestTags.thorchainBondsClose)
                }
            }
            .onAppear {
                visible = true
                viewModel.onShown()
            }
            .onDisappear {
                visible = false
                viewModel.onHidden()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                viewModel.onHidden()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                if visible {
                    viewModel.onShown()
                }
            }
            .navigationDestination(for: ThorChainBondRoute.self) { route in
                destination(route: route)
            }
        }
    }

    @ViewBuilder private func destination(route: ThorChainBondRoute) -> some View {
        switch route {
        case let .form(action, nodeAddress, amount):
            ThorChainBondFormView(service: service, action: action, nodeAddress: nodeAddress, amount: amount, path: $path)
        case .nodes:
            ThorChainBondNodesView(service: service, path: $path)
        case let .node(nodeAddress):
            ThorChainBondNodeView(service: service, nodeAddress: nodeAddress, path: $path)
        case let .whitelistRequest(nodeAddress):
            ThorChainWhitelistRequestView(service: service, nodeAddress: nodeAddress, path: $path)
        case let .confirmation(confirmation):
            RegularSendView(sendData: confirmation.sendData, title: confirmation.title) {
                HudHelper.instance.show(banner: .sent)

                if confirmation.closesBonding {
                    isPresented = false
                } else {
                    path = NavigationPath()
                }
            }
        }
    }

    private func list() -> some View {
        ThorChainBondList(description: "thorchain.bond.description".localized) {
            totals()
            gap()
            nodes()
            requests()

            if viewModel.state.runebondUnavailable {
                ListSectionFooter(text: "thorchain.bond.runebond_unavailable".localized)
                    .padding(.horizontal, .margin16)
                    .bondListRow()
            }
        }
    }

    private func gap() -> some View {
        Color.clear
            .frame(height: .margin24)
            .bondListRow()
    }

    /// All three are always there, so nothing below them moves when RUNEBond answers.
    private func totals() -> some View {
        ListSection {
            total(title: "thorchain.bond.bonded".localized, value: viewModel.state.total, identifier: TestTags.thorchainBondsTotal)
            total(title: "thorchain.bond.earned".localized, value: viewModel.state.earned, identifier: TestTags.thorchainBondsEarned)
            total(title: "thorchain.bond.next_reward".localized, value: viewModel.state.nextReward, identifier: TestTags.thorchainBondsNextReward)
        }
        .padding(.horizontal, .margin16)
        .bondListRow()
    }

    private func total(title: String, value: String?, identifier: String) -> some View {
        Cell(
            middle: {
                MiddleTextIcon(text: title)
            },
            right: {
                if let value {
                    RightTextIcon(text: ComponentText(text: value, colorStyle: .primary))
                        .accessibilityIdentifier(identifier)
                } else {
                    LoaderIcon(size: .iconSize20)
                }
            }
        )
    }

    private func loadingRow() -> some View {
        LoaderIcon(size: .iconSize20)
            .frame(maxWidth: .infinity, minHeight: .heightCell64)
    }

    private var nodeRows: [NodeRow] {
        let state = viewModel.state
        var rows = state.bonds.map { NodeRow.bond($0) }

        if !state.bondsKnown {
            rows.append(.loading)
        } else if rows.isEmpty {
            rows.append(.empty)
        }

        if state.hiddenCount > 0 {
            rows.append(.hidden(count: state.hiddenCount))
        }

        return rows
    }

    private func nodes() -> some View {
        let rows = nodeRows

        return ForEach(rows) { row in
            view(row: row)
                .bondCardRow(first: row.id == rows.first?.id, last: row.id == rows.last?.id)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    // a node stays listed until its operator removes the wallet; one that holds no bond can be put away
                    if case let .bond(bond) = row, !bond.hasBond {
                        Button {
                            viewModel.hide(nodeAddress: bond.nodeAddress)
                        } label: {
                            Image("eye_off").renderingMode(.template)
                        }
                        .tint(.themeGray)
                        .accessibilityLabel("thorchain.bond.hide".localized)
                        .accessibilityIdentifier(TestTags.thorchainBondsNodeHide(bond.nodeAddress))
                    }
                }
        }
    }

    @ViewBuilder private func view(row: NodeRow) -> some View {
        switch row {
        case let .bond(bond):
            Cell(
                middle: {
                    MultiText(title: bond.title, subtitle: bond.status)
                },
                right: {
                    RightTextIcon(text: ComponentText(text: bond.amount, colorStyle: .primary), icon: viewModel.canAct ? "arrow_b_right" : nil)
                },
                action: viewModel.canAct ? { onTap(bond: bond) } : nil
            )
            .accessibilityIdentifier(TestTags.thorchainBondsNode(bond.nodeAddress))
        case .loading:
            loadingRow()
        case .empty:
            Cell(
                middle: {
                    ThemeText("thorchain.bond.empty".localized, style: .subhead, colorStyle: .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            )
        case let .hidden(count):
            Cell(
                middle: {
                    MiddleTextIcon(text: "thorchain.bond.hidden_nodes".localized(count))
                },
                right: {
                    ThemeText("thorchain.bond.show".localized, style: .subheadSB, colorStyle: .brand)
                },
                action: {
                    viewModel.showHidden()
                }
            )
            .accessibilityIdentifier(TestTags.thorchainBondsShowHidden)
        }
    }

    @ViewBuilder private func requests() -> some View {
        let requests = viewModel.state.requests

        if viewModel.state.requestsLoading || !requests.isEmpty {
            gap()

            ListSectionHeader(text: "thorchain.bond.requests".localized)
                .padding(.horizontal, .margin16)
                .bondListRow()

            if viewModel.state.requestsLoading {
                loadingRow()
                    .bondCardRow(first: true, last: true)
            } else {
                ForEach(requests, id: \.nodeAddress) { request in
                    Cell(
                        middle: {
                            MultiText(title: request.title, subtitle: request.subtitle)
                        },
                        right: {
                            RightTextIcon(text: ComponentText(text: request.amount, colorStyle: .primary), icon: "arrow_b_right")
                        },
                        action: {
                            onTap(request: request)
                        }
                    )
                    .accessibilityIdentifier(TestTags.thorchainBondsRequest(request.nodeAddress))
                    .bondCardRow(first: request.nodeAddress == requests.first?.nodeAddress, last: request.nodeAddress == requests.last?.nodeAddress)
                }
            }
        }
    }

    /// Bonding needs a node that lists this wallet. The list is where to find one and ask; the address entry is for a
    /// node arranged elsewhere.
    private func buttons() -> some View {
        VStack(spacing: .margin12) {
            ThemeButton(text: "thorchain.bond.find_node".localized) {
                path.append(ThorChainBondRoute.nodes)
            }
            .accessibilityIdentifier(TestTags.thorchainBondsFindNode)

            if viewModel.canAct {
                ThemeButton(text: "thorchain.bond.enter_node".localized, style: .secondary) {
                    path.append(ThorChainBondRoute.form(action: .bond, nodeAddress: nil, amount: nil))
                }
                .accessibilityIdentifier(TestTags.thorchainBondsEnterNode)
            }
        }
    }

    private func onTap(bond: ThorChainBondsViewModel.BondViewItem) {
        // with nothing bonded there is one thing to do, so no sheet to choose from
        guard bond.hasBond else {
            path.append(ThorChainBondRoute.form(action: .bond, nodeAddress: bond.nodeAddress, amount: nil))
            return
        }

        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            ThorChainBondNodeSheet(viewModel: viewModel, nodeAddress: bond.nodeAddress, isPresented: isPresented) { action in
                path.append(ThorChainBondRoute.form(action: action, nodeAddress: bond.nodeAddress, amount: nil))
            }
        }
    }

    private func onTap(request: ThorChainBondsViewModel.RequestViewItem) {
        // an approved request waits for its bond; any other is read, or made again, on the node's page
        if request.approved {
            path.append(ThorChainBondRoute.form(action: .bond, nodeAddress: request.nodeAddress, amount: request.intendedBond))
        } else {
            path.append(ThorChainBondRoute.node(nodeAddress: request.nodeAddress))
        }
    }
}

/// A row of the node section.
private enum NodeRow: Identifiable {
    case bond(ThorChainBondsViewModel.BondViewItem)
    /// The wallet's nodes have never been read: that there is no bond is not known.
    case loading
    case empty
    case hidden(count: Int)

    var id: String {
        switch self {
        case let .bond(bond): return bond.nodeAddress
        case .loading: return "loading"
        case .empty: return "empty"
        case .hidden: return "hidden"
        }
    }
}

/// What can be done with a node that holds a bond. Reads the page's current state, so amounts hidden while the sheet is
/// up are hidden in it too, and closes when the node leaves the page.
private struct ThorChainBondNodeSheet: View {
    @ObservedObject var viewModel: ThorChainBondsViewModel
    let nodeAddress: String
    @Binding var isPresented: Bool
    let onAction: (ThorChainBondAction) -> Void

    private var bond: ThorChainBondsViewModel.BondViewItem? {
        viewModel.state.bonds.first { $0.nodeAddress == nodeAddress }
    }

    var body: some View {
        BottomSheetView(items: bond.map { items(bond: $0) } ?? [])
            .onChange(of: bond == nil) { _, missing in
                if missing {
                    isPresented = false
                }
            }
    }

    private func items(bond: ThorChainBondsViewModel.BondViewItem) -> [BSModule.Item] {
        let lines = [
            "\(bond.status) · \(bond.amount)",
            bond.earned.map { "thorchain.bond.earned_on_node".localized($0) },
            bond.nextReward.map { "thorchain.bond.next_reward_on_node".localized($0) },
        ]

        return [
            .title(icon: ComponentImage.icon(name: "lock", size: CGSize(width: .iconSize72, height: .iconSize72), colorStyle: nil), title: bond.title),
            // the row shows a name or a few characters; this is the node the buttons act on
            .text(text: bond.nodeAddress),
            .text(text: lines.compactMap { $0 }.joined(separator: "\n")),
            .buttonGroup(.init(buttons: [
                .init(style: .primary, title: "thorchain.bond.bond_more".localized, identifier: TestTags.thorchainBondsSheetBondMore) {
                    isPresented = false
                    onAction(.bond)
                },
                .init(style: .secondary, title: ThorChainBondAction.unbond.title, identifier: TestTags.thorchainBondsSheetUnbond) {
                    isPresented = false
                    onAction(.unbond)
                },
            ])),
        ]
    }
}
