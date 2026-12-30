import Kingfisher
import MarketKit
import SwiftUI

public struct SendView: View {
    @ObservedObject var viewModel: SendViewModel
    var additionalContent: AnyView?
    var onSendError: ((String) -> Void)?

    public init(viewModel: SendViewModel, additionalContent: AnyView? = nil, onSendError: ((String) -> Void)? = nil) {
        self.viewModel = viewModel
        self.additionalContent = additionalContent
        self.onSendError = onSendError
    }

    public var body: some View {
        ZStack {
            if let handler = viewModel.handler {
                switch viewModel.state {
                case .syncing, .success:
                    if let sendData = viewModel.sendData {
                        dataView(sendData: sendData, handler: handler)
                    } else {
                        VStack(spacing: .margin12) {
                            LoaderIcon()

                            if let syncingText = handler.syncingText {
                                Text(syncingText).textSubhead2()
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                case let .failed(error):
                    errorView(error: error)
                }
            } else {
                Text("No Handler")
            }
        }
        .toolbar {
            if let handler = viewModel.handler {
                let menuItems = menuItems(handler: handler)

                if !menuItems.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Group {
                            if menuItems.count > 1 {
                                Menu {
                                    ForEach(menuItems.indices, id: \.self) { index in
                                        let menuItem = menuItems[index]
                                        Button(menuItem.label, action: menuItem.action)
                                    }
                                } label: {
                                    Image("manage")
                                }
                            } else {
                                Button(action: menuItems[0].action) {
                                    Image("manage")
                                }
                            }
                        }
                        // Also disabled during the send itself — a settings edit mid-send
                        // triggers a re-quote/re-commit under the running session.
                        .disabled(!viewModel.state.isSuccess || viewModel.sending)
                    }
                }
            }
        }
        .onAppear {
            viewModel.autoQuoteIfRequired()
        }
        .onDisappear {
            viewModel.stopAutoQuoting()

            if viewModel.sending {
                viewModel.handler?.sendScreenClosed()
            }
        }
        .onReceive(viewModel.errorPublisher) { error in
            if let onSendError {
                onSendError(error)
                return
            }
            Coordinator.shared.present(type: .bottomSheet) { isPresented in
                BottomSheetView(
                    items: [
                        .title(icon: ThemeImage.error, title: "send.confirmation.unexpected_error".localized),
                        .text(text: "send.confirmation.unexpected_error.text".localized),
                        .buttonGroup(.init(buttons: [
                            .init(style: .secondary, title: "button.copy_error".localized, action: {
                                CopyHelper.copyAndNotify(value: error)
                                isPresented.wrappedValue = false
                            }),
                        ])),
                    ]
                )
            }

            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
        .onReceive(viewModel.retryPublisher) { error in
            if let onSendError {
                onSendError(error)
            } else {
                HudHelper.instance.show(banner: .error(string: error))
            }
        }
    }

    private func dataView(sendData: ISendData, handler: ISendHandler) -> some View {
        ScrollView {
            VStack(spacing: .margin16) {
                let sections = sendData.sections(baseToken: handler.baseToken, currency: viewModel.currency, rates: viewModel.rates)

                sections.sectionViews

                additionalContent

                let cautions = viewModel.cautions

                if !cautions.isEmpty {
                    VStack(spacing: .margin12) {
                        ForEach(cautions.indices, id: \.self) { index in
                            AlertCardView(caution: cautions[index])
                        }
                    }
                }
            }
            .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
        }
    }

    @ViewBuilder private func errorView(error: Error) -> some View {
        // A handler that authored a user-facing reason (a private send that cannot be quoted or
        // committed says exactly why, and often names an amount) gets to show it instead of the
        // generic copy.
        //
        // The gate is UserFacingError, NOT LocalizedError: this view is shared by every send flow,
        // and types like HsToolKit's NetworkManager.ResponseError conform to LocalizedError purely
        // for debug logging — its errorDescription is "[statusCode: …]\n<server response body>".
        // Anything not explicitly marked user-facing renders the generic placeholder, exactly as
        // it did before.
        let userFacingError = error as? UserFacingError
        let description = userFacingError?.errorDescription

        PlaceholderViewNew(
            icon: "warning_filled",
            title: description == nil ? nil : userFacingError?.failureReason,
            subtitle: description ?? "send.confirmation.failed_to_fetch_data".localized
        ) {
            ThemeButton(text: "button.copy_error".localized, style: .secondary, mode: .transparent, size: .small) {
                CopyHelper.copyAndNotify(value: error.smartDescription)
            }
            .accessibilityIdentifier(TestTags.sendErrorCopy)
        }
    }

    private func menuItems(handler: ISendHandler) -> [SendMenuItem] {
        var menuItems = [SendMenuItem]()

        if let transactionService = viewModel.transactionService {
            if let feeData = viewModel.sendData?.feeData {
                menuItems.append(
                    .init(label: "send.confirmation.edit_fee".localized) {
                        viewModel.stopAutoQuoting()

                        Coordinator.shared.present { _ in
                            FeeSettingsViewFactory.createSettingsView(
                                transactionService: transactionService,
                                feeData: feeData,
                                feeToken: handler.baseToken,
                                currency: viewModel.currency,
                                feeTokenRate: viewModel.rates[handler.baseToken.coin.uid]
                            )
                        } onDismiss: {
                            viewModel.autoQuoteIfRequired()
                        }
                    }
                )
            }

            if let service = transactionService as? EvmTransactionService, service.nonceEditable {
                menuItems.append(
                    .init(label: "send.confirmation.transaction_nonce".localized) {
                        viewModel.stopAutoQuoting()

                        Coordinator.shared.present { _ in
                            TransactionNonceView(service: service)
                        } onDismiss: {
                            viewModel.autoQuoteIfRequired()
                        }
                    }
                )
            }
        }

        return menuItems + handler.menuItems
    }
}
