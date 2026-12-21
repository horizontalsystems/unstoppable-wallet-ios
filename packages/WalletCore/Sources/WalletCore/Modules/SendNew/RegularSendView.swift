import MarketKit
import SwiftUI

public struct RegularSendView: View {
    @StateObject var sendViewModel: SendViewModel

    private let title: String?
    private let onSuccess: () -> Void

    public init(
        sendData: SendData,
        address: String? = nil,
        addressBlockchainType: BlockchainType? = nil,
        title: String? = nil,
        feePriority: FeePriority? = nil,
        onSuccess: @escaping () -> Void
    ) {
        _sendViewModel = .init(wrappedValue: SendViewModel(sendData: sendData, address: address, addressBlockchainType: addressBlockchainType, feePriority: feePriority))
        self.title = title
        self.onSuccess = onSuccess
    }

    private var showSlideButton: Bool {
        if sendViewModel.sending {
            return true
        }
        guard case .success = sendViewModel.state else { return false }
        return sendViewModel.sendData != nil && sendViewModel.canSend && !sendViewModel.expired
    }

    public var body: some View {
        ThemeView {
            BottomGradientWrapper {
                SendView(viewModel: sendViewModel)
            } bottomContent: {
                if showSlideButton {
                    SlideButton(
                        styling: .text(start: sendViewModel.sendData?.resolvedSendButtonTitle ?? "send.confirmation.slide_to_send".localized, end: "", success: ""),
                        identifier: TestTags.confirmSend,
                        action: {
                            try await sendViewModel.send()
                        }, completion: {
                            onSuccess()
                        }
                    )
                } else {
                    switch sendViewModel.state {
                    case .syncing:
                        if sendViewModel.sendData != nil {
                            ThemeButton(text: "send.confirmation.refreshing".localized, spinner: true, style: .secondary) {}
                                .disabled(true)
                        }
                    case .success:
                        if let title = sendViewModel.sendData?.resolvedSendButtonTitle {
                            ThemeButton(text: title, style: .secondary) {}
                                .disabled(true)
                        } else {
                            ThemeButton(text: "send.confirmation.refresh".localized, style: .secondary) {
                                sendViewModel.sync()
                            }
                        }
                    case .failed:
                        // After a send that may have reached the network the screen only shows why: no new quote
                        if sendViewModel.maybeSentError == nil {
                            ThemeButton(text: "send.confirmation.refresh".localized, style: .secondary) {
                                sendViewModel.sync()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title ?? "send.confirmation.title".localized)
        .navigationBarTitleDisplayMode(.inline)
    }
}

public struct RegularSendViewWrapper: View {
    let sendData: SendData
    let address: String?
    let addressBlockchainType: BlockchainType?
    @Binding var isPresented: Bool
    let onSuccess: () -> Void

    @State private var path = NavigationPath()

    public init(sendData: SendData, address: String?, addressBlockchainType: BlockchainType? = nil, isPresented: Binding<Bool>, onSuccess: @escaping () -> Void) {
        self.sendData = sendData
        self.address = address
        self.addressBlockchainType = addressBlockchainType
        _isPresented = isPresented
        self.onSuccess = onSuccess
    }

    public var body: some View {
        ThemeNavigationStack(path: $path) {
            RegularSendView(sendData: sendData, address: address, addressBlockchainType: addressBlockchainType) {
                isPresented = false
                onSuccess()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        isPresented = false
                    }) {
                        Image("close")
                    }
                }
            }
        }
    }
}
