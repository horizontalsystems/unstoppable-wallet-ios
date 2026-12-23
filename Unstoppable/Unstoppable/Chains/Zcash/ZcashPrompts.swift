import SwiftUI
import WalletCore

/// The two bottom sheets that offer shielding and migration, shared by the token page and the package's requests.
/// Main thread.
enum ZcashPrompts {
    /// `sendData` is read in the shield screen's view builder, after Shield is tapped, so it carries the balance of the
    /// moment the screen is first built: the builder may run again on re-renders, but the send view keeps its own state
    /// (a `@StateObject` made from the first value), so later values are not used.
    static func presentShield(title: String, description: String, sendData: @escaping () -> SendData) {
        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(
                items: [
                    .title(icon: ThemeImage.shieldOff, title: title),
                    .text(text: description),
                    .buttonGroup(.init(buttons: [
                            .init(style: .secondary, title: "button.cancel".localized) {
                                isPresented.wrappedValue = false
                            },
                            .init(style: .primary, title: "balance.token.shield".localized) {
                                isPresented.wrappedValue = false

                                Coordinator.shared.present { _ in
                                    ThemeNavigationStack {
                                        // read at build time, not on the tap, as the token page did before
                                        ShieldSendView(sendData: sendData())
                                    }
                                }
                            },
                        ],
                        alignment: .horizontal)),
                ]
            )
        }
    }

    static func presentMigration(sendData: SendData) {
        Coordinator.shared.present(type: .bottomSheet) { isPresented in
            BottomSheetView(
                items: [
                    .title(icon: ThemeImage.warning, title: "balance.token.migration.detected.title".localized),
                    .text(text: "balance.token.migration.detected.description".localized),
                    .buttonGroup(.init(buttons: [
                            .init(style: .secondary, title: "button.cancel".localized) {
                                isPresented.wrappedValue = false
                            },
                            .init(style: .primary, title: "balance.token.migrate".localized) {
                                isPresented.wrappedValue = false

                                Coordinator.shared.present { _ in
                                    ThemeNavigationStack {
                                        MigrationSendView(sendData: sendData)
                                    }
                                }
                            },
                        ],
                        alignment: .horizontal)),
                ]
            )
        }
    }
}
