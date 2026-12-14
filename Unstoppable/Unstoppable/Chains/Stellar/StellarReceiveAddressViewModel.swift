import Combine
import Foundation
import SwiftUI
import WalletCore
import WalletStellar

class StellarReceiveAddressViewModel: BaseReceiveAddressViewModel {
    private var cancellables = Set<AnyCancellable>()

    @Published private(set) var activated: DataStatus<Bool> = .loading
    private var activationSendData: SendData?

    init(service: StellarReceiveAddressService, viewItemFactory: StellarReceiveAddressViewItemFactory) {
        super.init(service: service, viewItemFactory: viewItemFactory)

        service.statusUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.sync(state: $0)
            }
            .store(in: &cancellables)

        sync(state: service.state)
    }

    private func sync(state: DataStatus<ReceiveAddress>) {
        activationSendData = (state.data as? StellarReceiveAddressService.StellarAssetReceiveAddress)?.activationSendData

        activated = state.map { address in
            guard let address = address as? StellarReceiveAddressService.StellarAssetReceiveAddress else {
                return true
            }

            return address.activated
        }
    }

    override func popupButtons(mode: ReceiveAddressModule.PopupWarningItem.Mode, isPresented: Binding<Bool>) -> [ButtonGroupViewModel.ButtonItem] {
        if mode is ActivateStellarAssetMode {
            return [
                .init(style: .primary, title: "deposit.activate".localized) { [weak self] in
                    isPresented.wrappedValue = false

                    guard let sendData = self?.activationSendData else {
                        return
                    }

                    Coordinator.shared.present { isPresented in
                        ThemeNavigationStack {
                            RegularSendView(sendData: sendData) {
                                HudHelper.instance.show(banner: .sent)
                                isPresented.wrappedValue = false
                            }
                        }
                    }
                },
                .init(style: .secondary, mode: .transparent, title: "button.later".localized) {
                    isPresented.wrappedValue = false
                },
            ]
        }

        return super.popupButtons(mode: mode, isPresented: isPresented)
    }
}

extension StellarReceiveAddressViewModel {
    class ActivateStellarAssetMode: ReceiveAddressModule.PopupWarningItem.Mode {}
}

extension ReceiveAddressModule.PopupWarningItem.Mode {
    static let activateStellarAsset = StellarReceiveAddressViewModel.ActivateStellarAssetMode()
}
