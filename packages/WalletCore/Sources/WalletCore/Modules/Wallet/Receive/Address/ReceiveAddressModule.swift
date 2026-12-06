import Foundation
import SwiftUI
import UIKit

public enum ReceiveAddressModule {
    struct ErrorItem: Error {
        let icon: String
        let text: String
        let retryAction: (() -> Void)?

        init(icon: String, text: String, retryAction: (() -> Void)? = nil) {
            self.icon = icon
            self.text = text
            self.retryAction = retryAction
        }
    }

    struct QrItem {
        let address: String
        let uri: String?
        let networkName: String?
        let networkIdentifier: String?

        init(address: String, uri: String?, networkName: String?, networkIdentifier: String? = nil) {
            self.address = address
            self.uri = uri
            self.networkName = networkName
            self.networkIdentifier = networkIdentifier
        }
    }

    public struct DescriptionItem {
        let text: String

        public init(text: String) {
            self.text = text
        }
    }

    public struct PopupWarningItem: Equatable, Identifiable {
        let title: String
        let description: DescriptionItem
        let mode: Mode

        public init(title: String, description: DescriptionItem, mode: Mode) {
            self.title = title
            self.description = description
            self.mode = mode
        }

        public static func == (lhs: PopupWarningItem, rhs: PopupWarningItem) -> Bool {
            lhs.title == rhs.title &&
                lhs.description.text == rhs.description.text
        }

        public var id: String {
            title + description.text
        }

        open class Mode {
            public init() {}
        }
    }

    enum PopupWarning: Equatable {
        case none
        case item(PopupWarningItem)
    }

    enum ActionType: Equatable {
        case amount
        case share
        case copy

        var title: String {
            switch self {
            case .amount: return "deposit.set_amount".localized
            case .share: return "deposit.share_address".localized
            case .copy: return "deposit.copy_address".localized
            }
        }

        var icon: String {
            switch self {
            case .amount: return "pen"
            case .share: return "share"
            case .copy: return "copy"
            }
        }

        var identifier: String {
            switch self {
            case .amount: return TestTags.receiveSetAmount
            case .share: return TestTags.receiveShare
            case .copy: return TestTags.receiveCopy
            }
        }
    }

    struct HighlightedDescription {
        let text: String
        let type: AlertCardView.CardType
    }

    struct ViewItem {
        let copyValue: String
        let highlightedDescription: HighlightedDescription?
        let qrItem: QrItem
        let amount: String?

        static func empty(address: String) -> Self {
            .init(
                copyValue: address,
                highlightedDescription: nil,
                qrItem: .init(address: address, uri: nil, networkName: nil),
                amount: nil
            )
        }
    }
}

extension ReceiveAddressModule {
    static func addressProvider(wallet: Wallet) -> ICurrentAddressProvider {
        BaseReceiveAddressService(wallet: wallet)
    }

    @ViewBuilder static func instance(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)? = nil) -> some View {
        if let view = Core.shared.registry.receiveCapability(for: wallet.token.blockchainType)?.receiveAddressView(wallet: wallet, onDismiss: onDismiss) {
            view
        } else {
            legacyInstance(wallet: wallet, path: path, onDismiss: onDismiss)
        }
    }

    @ViewBuilder private static func legacyInstance(wallet: Wallet, path: Binding<NavigationPath>, onDismiss: (() -> Void)?) -> some View {
        switch wallet.token.blockchainType {
        case .bitcoin, .bitcoinCash, .litecoin, .dash, .ecash: HDReceiveAddressView(wallet: wallet, onDismiss: onDismiss)
        case .tron: TronReceiveAddressView(wallet: wallet, onDismiss: onDismiss)
        #if canImport(MoneroKit)
            case .monero: MoneroReceiveAddressView(wallet: wallet, onDismiss: onDismiss)
        #endif
        #if canImport(ZODLSwiftWalletSDK)
            case .zcash:
                if ZcashAdapter.hasTransparentAddress(accountType: wallet.account.type) {
                    ZcashReceiveAddressSelectView(wallet: wallet, path: path, onDismiss: onDismiss)
                } else {
                    // a viewing key without the transparent component has only the shielded address to show
                    ZcashReceiveAddressSelectView.addressView(wallet: wallet, addressType: .shielded, onDismiss: onDismiss)
                }
        #endif
        default:
            let service = BaseReceiveAddressService(wallet: wallet)
            let viewModel = BaseReceiveAddressViewModel(service: service, viewItemFactory: ReceiveAddressViewItemFactory())

            BaseReceiveAddressView(viewModel: viewModel, content: {}, onDismiss: onDismiss)
        }
    }
}
