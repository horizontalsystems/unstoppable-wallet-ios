import SwiftUI

struct SyncErrorView: View {
    let onRetry: () -> Void

    var body: some View {
        PlaceholderViewNew(icon: "sync_error", subtitle: "sync_error".localized) {
            ThemeButton(text: "button.retry".localized, style: .secondary, mode: .transparent, size: .small) {
                onRetry()
            }
            .accessibilityIdentifier(TestTags.syncErrorRetry)
        }
    }
}
