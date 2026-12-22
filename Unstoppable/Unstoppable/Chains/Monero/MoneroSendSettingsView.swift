import Combine
import Foundation
import SwiftUI
import WalletCore
import WalletMonero

struct MoneroSendSettingsView: View {
    @StateObject var viewModel: MoneroSendSettingsViewModel
    var onChangeSettings: () -> Void

    @State private var path = NavigationPath()

    @Environment(\.presentationMode) private var presentationMode

    init(service: MoneroSendSettingsService, onChangeSettings: @escaping () -> Void) {
        _viewModel = .init(wrappedValue: MoneroSendSettingsViewModel(service: service))
        self.onChangeSettings = onChangeSettings
    }

    var body: some View {
        ThemeNavigationStack(path: $path) {
            ScrollableThemeView {
                VStack(spacing: .margin32) {
                    VStack(spacing: 0) {
                        ListSection {
                            Cell(
                                middle: {
                                    MultiText(title: "send.unspent_outputs".localized, subtitle: "send.unspent_outputs.description".localized)
                                },
                                right: {
                                    ThemeText(viewModel.utxos, style: .subheadSB).disclosure()
                                },
                                action: {
                                    path.append(Route.outputSelector)
                                }
                            )
                        }
                    }
                }
                .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
            }
            .navigationTitle("fee_settings".localized)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .outputSelector:
                    MoneroOutputSelectorView(service: viewModel.service)
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        viewModel.reset()
                    }) {
                        Image("reset")
                    }
                    .disabled(!viewModel.resetEnabled)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(action: {
                        onChangeSettings()
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Image("check")
                    }
                    .modifier(ConfirmationButtonStyle())
                }
            }
        }
    }
}

extension MoneroSendSettingsView {
    private enum Route: Hashable {
        case outputSelector
    }
}

@MainActor
final class MoneroSendSettingsViewModel: ObservableObject {
    private var cancellables = Set<AnyCancellable>()

    /// The view passes it to the output selector.
    let service: MoneroSendSettingsService

    @Published private(set) var resetEnabled: Bool
    @Published private(set) var utxos: String = ""

    init(service: MoneroSendSettingsService) {
        self.service = service

        resetEnabled = service.settingsModified

        service.settingsModifiedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.resetEnabled = $0 }
            .store(in: &cancellables)

        service.balancePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncUtxos() }
            .store(in: &cancellables)

        syncUtxos()
    }

    private func syncUtxos() {
        guard let selectedIds = service.selectedIds else {
            utxos = "send.unspent_outputs.auto".localized
            return
        }

        utxos = [selectedIds.count.description, service.outputCount.description].joined(separator: " / ")
    }

    func reset() {
        service.select(ids: nil)
        resetEnabled = service.settingsModified
    }
}
