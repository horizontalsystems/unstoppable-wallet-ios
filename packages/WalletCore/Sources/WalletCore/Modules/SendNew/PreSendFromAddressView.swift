import SwiftUI

/// The Send screen pushed from Enter Address. Its host keeps the view model across the trips back there, so nothing
/// entered on the form is lost; the recipient row goes back to Enter Address as the back button does.
struct PreSendFromAddressView: View {
    let viewModel: PreSendTabsViewModel

    @Binding var path: NavigationPath
    @Binding var isPresented: Bool

    var body: some View {
        PreSendView(
            viewModel: viewModel,
            recipientRow: .editable {
                if !path.isEmpty {
                    path.removeLast()
                }
            },
            path: $path,
            isPresented: $isPresented
        )
        .toolbarRole(.editor)
    }
}

extension PreSendFromAddressView {
    /// Next on Enter Address, before the push: the kept form takes the chosen address on the tab shown; with none kept
    /// yet, `make` builds it with that address. The hosts differ only in `make`.
    static func next(kept: Binding<PreSendTabsViewModel?>, address: ResolvedAddress, make: () -> PreSendTabsViewModel) {
        if let viewModel = kept.wrappedValue {
            viewModel.set(address: address)
        } else {
            kept.wrappedValue = make()
        }
    }
}
