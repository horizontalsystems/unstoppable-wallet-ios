import Combine
import MarketKit
import SwiftUI

struct SendAddressView: View {
    private let token: Token
    private let address: String?
    private let buttonTitle: String
    private let fromAddress: String?
    private let walletsPurpose: OtherWalletAddresses.Purpose
    private let addressUpdates: AnyPublisher<String?, Never>?
    private let onSelect: (ResolvedAddress) -> Void

    init(
        token: Token,
        fromAddress: String?,
        address: String? = nil,
        buttonTitle: String = "button.apply".localized,
        walletsPurpose: OtherWalletAddresses.Purpose = .swap,
        addressUpdates: AnyPublisher<String?, Never>? = nil,
        onSelect: @escaping (ResolvedAddress) -> Void
    ) {
        self.token = token
        self.fromAddress = fromAddress
        self.address = address
        self.buttonTitle = buttonTitle
        self.walletsPurpose = walletsPurpose
        self.addressUpdates = addressUpdates
        self.onSelect = onSelect
    }

    init(
        wallet: Wallet,
        address: String? = nil,
        buttonTitle: String = "button.apply".localized,
        walletsPurpose: OtherWalletAddresses.Purpose = .swap,
        addressUpdates: AnyPublisher<String?, Never>? = nil,
        onSelect: @escaping (ResolvedAddress) -> Void
    ) {
        self.init(
            token: wallet.token,
            fromAddress: Core.shared.adapterManager.depositAdapter(for: wallet)?.receiveAddress.address,
            address: address,
            buttonTitle: buttonTitle,
            walletsPurpose: walletsPurpose,
            addressUpdates: addressUpdates,
            onSelect: onSelect
        )
    }

    var body: some View {
        ThemeView {
            AddressView(token: token, buttonTitle: buttonTitle, destination: .send(fromAddress: fromAddress), address: address, allowRemoval: false, walletsPurpose: walletsPurpose, addressUpdates: addressUpdates) { resolvedAddress in
                if let resolvedAddress {
                    onSelect(resolvedAddress)
                }
            }
        }
        .navigationTitle("address.title".localized)
    }
}

/// Enter Address in a sheet, for the swap recipients (CrossPay, Split Swap): the output may go to any address, the
/// account's own included, so no self-send check applies
struct SendAddressViewWrapper: View {
    let token: Token
    let address: String?
    let walletsPurpose: OtherWalletAddresses.Purpose
    @Binding var isPresented: Bool
    let onSelect: (ResolvedAddress) -> Void

    init(
        token: Token,
        address: String?,
        walletsPurpose: OtherWalletAddresses.Purpose = .swap,
        isPresented: Binding<Bool>,
        onSelect: @escaping (ResolvedAddress) -> Void
    ) {
        self.token = token
        self.address = address
        self.walletsPurpose = walletsPurpose
        _isPresented = isPresented
        self.onSelect = onSelect
    }

    var body: some View {
        ThemeNavigationStack {
            SendAddressView(token: token, fromAddress: nil, address: address, walletsPurpose: walletsPurpose) { resolvedAddress in
                onSelect(resolvedAddress)
                isPresented = false
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        isPresented = false
                    }) {
                        Image("close")
                    }
                    .accessibilityIdentifier(TestTags.sheetClose)
                }
            }
        }
    }
}
