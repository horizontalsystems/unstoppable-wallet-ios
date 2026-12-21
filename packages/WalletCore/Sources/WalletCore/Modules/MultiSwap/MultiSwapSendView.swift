import MarketKit
import SwiftUI

struct MultiSwapSendView: View {
    @StateObject var sendViewModel: SendViewModel

    private let onFinish: () -> Void

    init(tokenIn: Token, tokenOut: Token, amountIn: Decimal, provider: IMultiSwapProvider, multiSwapQuote: MultiSwapQuote, recipientHolder: SwapExternalRecipientHolder, onFinish: @escaping () -> Void) {
        self.init(
            sendData: .swap(tokenIn: tokenIn, tokenOut: tokenOut, amountIn: amountIn, provider: provider, multiSwapQuote: multiSwapQuote, recipientHolder: recipientHolder),
            onFinish: onFinish
        )
    }

    init(sendData: SendData, onFinish: @escaping () -> Void) {
        _sendViewModel = .init(wrappedValue: SendViewModel(sendData: sendData))
        self.onFinish = onFinish
    }

    private var showSlideButton: Bool {
        if sendViewModel.sending {
            return true
        }
        guard case .success = sendViewModel.state else { return false }
        return sendViewModel.canSend && !sendViewModel.expired
    }

    var body: some View {
        ThemeView {
            BottomGradientWrapper {
                SendView(viewModel: sendViewModel)
            } bottomContent: {
                if showSlideButton {
                    SlideButton(
                        styling: .text(start: "swap.confirmation.slide_to_swap".localized, end: "", success: ""),
                        action: {
                            try await sendViewModel.send()
                        }, completion: {
                            HudHelper.instance.show(banner: .swapped)
                            onFinish()
                        }
                    )
                } else {
                    switch sendViewModel.state {
                    case .syncing:
                        if sendViewModel.sendData != nil {
                            ThemeButton(text: "swap.quoting".localized, spinner: true, style: .secondary) {}
                                .disabled(true)
                        }
                    case .failed:
                        // After a send that may have reached the network the screen only shows why: no new quote
                        if sendViewModel.maybeSentError == nil {
                            ThemeButton(text: "send.confirmation.refresh".localized, style: .secondary) {
                                sendViewModel.sync()
                            }
                        }
                    case .success:
                        // not sendable: the cautions explain why and the next silent refresh re-previews
                        EmptyView()
                    }
                }
            }
        }
        .navigationTitle("swap.confirmation.title".localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
    }
}
