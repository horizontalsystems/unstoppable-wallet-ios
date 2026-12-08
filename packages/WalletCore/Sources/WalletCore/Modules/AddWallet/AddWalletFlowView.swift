import SwiftUI

/// The root of a create / import flow modal: the flow's first screen with the one close button.
struct AddWalletFlowView: View {
    let flow: AddWalletPresenter.Flow
    @Binding var isPresented: Bool
    let onComplete: () -> Void

    var body: some View {
        content
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        isPresented = false
                    }) {
                        Image("close")
                    }
                    .accessibilityIdentifier(TestTags.onboardingClose)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch flow {
        case .createStandard:
            CreateAccountView(walletType: .regular, isPresented: completionBinding)
        case .createPasskey:
            CreateAccountView(walletType: .passkey, isPresented: completionBinding)
        case .restoreMnemonic:
            RestoreMnemonicView(isParentPresented: completionBinding)
        case .restorePrivateKey:
            RestorePrivateKeyView(isParentPresented: completionBinding)
        case let .restoreCoins(login):
            RestoreCoinsView(accountName: login.accountName, accountType: login.accountType, isParentPresented: completionBinding)
        case .restoreBackup:
            RestoreBackupListView(isParentPresented: completionBinding, showClose: false)
        case .watch:
            WatchView(isPresented: completionBinding, showClose: false)
        }
    }

    /// The flow screens write `false` here only when a wallet was added; the close button and a swipe-down
    /// write `isPresented` directly, so they never report completion.
    private var completionBinding: Binding<Bool> {
        Binding(
            get: { isPresented },
            set: { presented in
                if !presented {
                    isPresented = false
                    onComplete()
                }
            }
        )
    }
}
