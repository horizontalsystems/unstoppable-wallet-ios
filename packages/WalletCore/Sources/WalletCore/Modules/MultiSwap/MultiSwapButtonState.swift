struct MultiSwapButtonState {
    let title: String
    let style: ThemeButton.Style
    let disabled: Bool
    let showProgress: Bool
    let preSwapStep: MultiSwapPreSwapStep?
    let identifier: String

    init(title: String, style: ThemeButton.Style = .secondary, disabled: Bool = false, showProgress: Bool = false, preSwapStep: MultiSwapPreSwapStep? = nil, identifier: String = TestTags.swapNext) {
        self.title = title
        self.style = style
        self.disabled = disabled
        self.showProgress = showProgress
        self.preSwapStep = preSwapStep
        self.identifier = identifier
    }
}
