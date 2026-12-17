import SwiftUI

/// The bottom sheet Send and CrossPay show on `Next` for a recipient the phishing check flagged
enum RiskyAddressAlert {
    /// `onChangeAddress`: goes back to where the address is entered; nil: the sheet only closes
    @MainActor static func present(onChangeAddress: (() -> Void)?, onContinue: @escaping () -> Void) {
        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(
                items: [
                    .title(icon: ThemeImage.error, title: "send.address.phishing_alert.title".localized),
                    .text(text: "send.address.phishing_alert.description".localized),
                    .buttonGroup(.init(buttons: [
                        .init(style: .secondary, title: "send.address.change_address".localized, identifier: TestTags.riskyAddressCancel) {
                            isPresented.wrappedValue = false
                            onChangeAddress?()
                        },
                        .init(style: .secondary, mode: .transparent, title: "send.continue_anyway".localized, identifier: TestTags.riskyAddressContinue) {
                            isPresented.wrappedValue = false
                            onContinue()
                        },
                    ])),
                ]
            )
        }
    }
}
