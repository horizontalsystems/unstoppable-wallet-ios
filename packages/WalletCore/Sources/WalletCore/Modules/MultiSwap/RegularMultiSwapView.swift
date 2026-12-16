import MarketKit
import SwiftUI

struct RegularMultiSwapView: View {
    @Environment(\.presentationMode) private var presentationMode

    @StateObject private var viewModel: MultiSwapViewModel
    @StateObject private var splitViewModel: SplitSwapViewModel
    @StateObject private var crossPayViewModel: CrossPayViewModel
    @State private var sendPresented = false
    @State private var splitRecipientsPresented = false
    @State private var splitSendPresented = false
    @State private var crossPayConfirmation: CrossPayConfirmation?

    init(token: Token? = nil, tokenOut: Token? = nil) {
        _viewModel = StateObject(wrappedValue: MultiSwapViewModel(token: token, tokenOut: tokenOut))
        // same entry tokens as the Standard tab, independent afterwards
        _splitViewModel = StateObject(wrappedValue: SplitSwapViewModel(token: token, tokenOut: tokenOut))
        // the given token is the one paid with, `tokenOut` the one the recipient gets
        _crossPayViewModel = StateObject(wrappedValue: CrossPayViewModel(tokenIn: token, tokenOut: tokenOut))
    }

    var body: some View {
        ThemeNavigationStack {
            MultiSwapView(
                viewModel: viewModel,
                splitViewModel: splitViewModel,
                crossPayViewModel: crossPayViewModel,
                sendPresented: $sendPresented,
                splitRecipientsPresented: $splitRecipientsPresented,
                crossPayConfirmation: $crossPayConfirmation,
                autoFocus: true
            )
            .navigationDestination(isPresented: $sendPresented) {
                MultiSwapSendDestinationView(viewModel: viewModel) {
                    presentationMode.wrappedValue.dismiss()
                }
            }
            .navigationDestination(item: $crossPayConfirmation) { confirmation in
                CrossPaySendDestinationView(confirmation: confirmation) {
                    presentationMode.wrappedValue.dismiss()
                }
            }
            .onReceive(crossPayViewModel.accountChangedSubject) {
                // a confirmation made for the previous account is not sent from the new one
                crossPayConfirmation = nil
            }
            .navigationDestination(isPresented: $splitRecipientsPresented) {
                SplitSwapRecipientsView(viewModel: splitViewModel) {
                    splitSendPresented = true
                }
                .navigationDestination(isPresented: $splitSendPresented) {
                    SplitSwapSendDestinationView(viewModel: splitViewModel) {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .navigationTitle("swap.title".localized)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Image("close")
                    }
                    .accessibilityIdentifier(TestTags.sheetClose)
                }
            }
        }
    }
}
