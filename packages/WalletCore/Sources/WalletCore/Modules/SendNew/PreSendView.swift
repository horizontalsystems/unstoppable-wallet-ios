import MarketKit
import SwiftUI

/// The Send screen. Its view model belongs to the host: the Enter Address flow keeps it across the trips back there
/// (`PreSendFromAddressView`), Donate makes one for its fixed recipient (`DonatePreSendView`).
struct PreSendView: View {
    @ObservedObject var viewModel: PreSendTabsViewModel
    let recipientRow: PreSendRecipientRow

    @Binding var path: NavigationPath
    @Binding var isPresented: Bool

    @State private var tabSwitched = false

    init(viewModel: PreSendTabsViewModel, recipientRow: PreSendRecipientRow, path: Binding<NavigationPath>, isPresented: Binding<Bool>) {
        self.viewModel = viewModel
        self.recipientRow = recipientRow
        _path = path
        _isPresented = isPresented
    }

    var body: some View {
        ThemeView(style: .list) {
            VStack(spacing: 0) {
                if viewModel.tabs.count > 1 {
                    FolderTabHeaderView(items: viewModel.tabs, currentItem: $viewModel.currentTab) {
                        FolderTabHeaderView.Tab(title: $0.title, icon: $0.icon, accessibilityIdentifier: $0.identifier)
                    }
                }

                FolderTabContentView(items: viewModel.tabs, currentItem: viewModel.currentTab) { tab in
                    switch tab {
                    case .standard:
                        StandardPreSendTabView(viewModel: viewModel.standard, recipientRow: recipientRow, autoFocus: !tabSwitched, path: $path, isPresented: $isPresented)
                    case .privateSend:
                        PrivatePreSendTabView(viewModel: viewModel.privateSend, recipientRow: recipientRow, autoFocus: !tabSwitched, path: $path, isPresented: $isPresented)
                    }
                }
            }
        }
        .onChange(of: viewModel.currentTab) {
            // the keyboard opens with the screen only: a tab shown by a switch does not take the focus
            tabSwitched = true
        }
        .navigationDestination(for: ConfirmationData.self) { data in
            RegularSendView(sendData: data.sendData, address: data.address, addressBlockchainType: data.addressBlockchainType) {
                HudHelper.instance.show(banner: .sent)
                isPresented = false
            }
            .toolbarRole(.editor)
        }
        .navigationTitle(viewModel.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if let handler = viewModel.handler, viewModel.hasSettingsScreen {
                    Button(action: {
                        Coordinator.shared.present { _ in
                            PreSendSettingsScreen.view(handler: handler) {
                                viewModel.syncSendData()
                            }
                        }
                    }) {
                        Image("manage")
                            .modifier(ToolbarBadgeModifier(visible: viewModel.settingsModified))
                    }
                    .accessibilityIdentifier(TestTags.sendSettings)
                }
            }
        }
    }
}

extension PreSendView {
    struct ConfirmationData: Hashable, Equatable {
        let id = UUID()
        let sendData: SendData
        let address: String?
        let addressBlockchainType: BlockchainType?

        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.id == rhs.id
        }
    }
}
