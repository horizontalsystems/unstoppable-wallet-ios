import Combine
import SwiftUI

private let qrSize: CGFloat = 203
private let appIconSize: CGFloat = 47

public struct BaseReceiveAddressView<Content: View>: View {
    @StateObject private var viewModel: BaseReceiveAddressViewModel
    private let content: () -> Content

    var onDismiss: (() -> Void)?

    @Environment(\.presentationMode) private var presentationMode

    public init(viewModel: BaseReceiveAddressViewModel, @ViewBuilder content: @escaping () -> Content, onDismiss: (() -> Void)?) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.content = content

        self.onDismiss = onDismiss
    }

    public var body: some View {
        ScrollableThemeView {
            ReceiveAddressBodyView(viewModel: viewModel, content: content)
        }
        .alertButtonTint(color: .themeBrand)
        .onFirstAppear {
            viewModel.onFirstAppear()
        }
        .onReceive(viewModel.popupPublisher) { popup in
            Coordinator.shared.present(type: .bottomSheet) { isPresented in
                BottomSheetView(
                    items: [
                        .title(icon: ThemeImage.warning, title: popup.title),
                        .text(text: popup.description.text),
                        .buttonGroup(.init(buttons: viewModel.popupButtons(mode: popup.mode, isPresented: isPresented))),
                    ]
                )
            }
        }
        .navigationTitle(viewModel.title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action: {
                    if let onDismiss {
                        onDismiss()
                    } else {
                        presentationMode.wrappedValue.dismiss()
                    }
                }) {
                    Image("check")
                }
            }
        }
    }
}
