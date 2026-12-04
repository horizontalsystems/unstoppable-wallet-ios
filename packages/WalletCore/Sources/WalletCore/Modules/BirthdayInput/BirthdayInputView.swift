import MarketKit
import SwiftUI

public struct BirthdayInputView: View {
    @StateObject private var viewModel: BirthdayInputViewModel
    @Environment(\.presentationMode) private var presentationMode

    private let blockchain: Blockchain

    @FocusState private var inputFocused: Bool

    public init(blockchain: Blockchain, initialHeight: Int? = nil, provider: IBirthdayInputProvider, onEnterBirthdayHeight: @escaping (Int) -> Void) {
        _viewModel = StateObject(wrappedValue: BirthdayInputViewModel(initialHeight: initialHeight, provider: provider, onEnterBirthdayHeight: onEnterBirthdayHeight))
        self.blockchain = blockchain
    }

    public var body: some View {
        ThemeNavigationStack {
            ThemeView {
                BottomGradientWrapper {
                    ScrollView {
                        VStack(spacing: 24) {
                            ThemeText(viewModel.initialHeight == nil ? "birthday_input.description".localized : "birthday_input.description.rescan".localized, style: .subhead)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)

                            VStack(spacing: 8) {
                                ThemeInput(
                                    buttons: ThemeInputButton.shortcuts(
                                        isEmpty: viewModel.heightString.isEmpty,
                                        whenEmpty: [
                                            .icon("date", identifier: TestTags.birthdayDate) {
                                                Coordinator.shared.present(type: .bottomSheet) { isPresented in
                                                    BirthdayPickerView(
                                                        date: viewModel.defaultDate,
                                                        startDate: viewModel.startDate,
                                                        isPresented: isPresented
                                                    ) { date in
                                                        viewModel.handle(date: date)
                                                    }
                                                }
                                            },
                                            .paste(identifier: TestTags.birthdayPaste) { string in
                                                viewModel.heightString = string.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                                            },
                                        ],
                                        deleteIdentifier: TestTags.birthdayClear,
                                        onDelete: {
                                            viewModel.heightString = ""
                                        }
                                    )
                                ) {
                                    InputTextView(
                                        placeholder: viewModel.placeholder,
                                        text: $viewModel.heightString
                                    )
                                    .keyboardType(.numberPad)
                                    .autocorrectionDisabled()
                                    .focused($inputFocused)
                                    .accessibilityIdentifier(TestTags.birthdayInput)
                                }

                                HStack {
                                    ThemeText("birthday_input.block_date".localized, style: .caption)
                                    Spacer()
                                    ThemeText(viewModel.date.map { DateHelper.instance.formatFullDateOnly(from: $0) } ?? "n/a".localized, style: .captionSB)
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                        .padding(EdgeInsets(top: 12, leading: 16, bottom: 32, trailing: 16))
                    }
                    .onTapGesture {
                        inputFocused = false
                    }
                } bottomContent: {
                    ThemeButton(text: viewModel.buttonTitle) {
                        viewModel.apply()
                        presentationMode.wrappedValue.dismiss()
                    }
                    .disabled(!viewModel.buttonEnabled)
                }
            }
            .navigationTitle(viewModel.initialHeight == nil ? blockchain.name : "birthday_height.title".localized)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Image("close")
                    }
                }
            }
        }
    }
}
