import Combine
import SwiftUI

struct RestoreBackupListView: View {
    @StateObject private var viewModel = RestoreBackupListViewModel()
    @Binding var isParentPresented: Bool
    var showClose = false

    @State private var filePickerPresented = false

    @State private var source: BackupModule.NamedSource?
    @State private var passphrasePresented = false

    var body: some View {
        Group {
            if viewModel.viewItems.isEmpty, viewModel.isLoading {
                ThemeView(style: .list) {
                    LoaderIcon()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if viewModel.viewItems.isEmpty {
                ThemeView(style: .list) {
                    PlaceholderViewNew(
                        icon: "cloud_off", subtitle: "restore.cloud.empty".localized
                    )
                }
            } else {
                ScrollableThemeView {
                    VStack(spacing: .margin24) {
                        HStack {
                            ThemeText("restore.cloud.description".localized, style: .subhead)
                            Spacer()
                        }
                        .padding(.horizontal, .margin16)

                        ListSection {
                            ForEach(viewModel.viewItems, id: \.filename) { item in
                                row(item: item)
                            }
                        }
                    }
                    .padding(EdgeInsets(top: .margin12, leading: .margin16, bottom: .margin32, trailing: .margin16))
                }
            }
        }
        .navigationTitle("restore.cloud.title".localized)
        .navigationDestination(isPresented: $passphrasePresented) {
            if let source {
                RestorePassphraseView(item: source, isParentPresented: $isParentPresented)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: {
                    filePickerPresented = true
                }) {
                    Image("arrow_in")
                }
            }

            if showClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: {
                        isParentPresented = false
                    }) {
                        Image("close")
                    }
                }
            }
        }
        .fileImporter(isPresented: $filePickerPresented, allowedContentTypes: [.json]) { result in
            if case let .success(url) = result {
                do {
                    source = try RestoreFileHelper.parse(url: url, destination: .files)
                    passphrasePresented = true
                } catch {
                    HudHelper.instance.show(banner: .error(string: "alert.cant_recognize".localized))
                }
            }
        }
        .onReceive(viewModel.restorePublisher) { source in
            self.source = source
            passphrasePresented = true
        }
        .onReceive(viewModel.deleteItemCompletedPublisher) { successful in
            if successful {
                HudHelper.instance.show(banner: .deleted)
            } else {
                HudHelper.instance.show(
                    banner: .error(string: "backup.cloud.cant_delete_file".localized)
                )
            }
        }
    }

    private func row(item: RestoreBackupListViewModel.BackupViewItem) -> some View {
        Cell(
            middle: {
                MultiText(
                    title: item.name,
                    badge: item.isFull ? "restore.cloud.full".localized : nil,
                    subtitle: item.description
                )
            },
            right: {
                if let walletCount = item.walletCount {
                    RightTextIcon(text: String(walletCount), icon: "arrow_b_right")
                } else {
                    Image.disclosureIcon
                }
            },
            action: {
                viewModel.didTap(filename: item.filename)
            }
        )
        .contextMenu {
            Button {
                viewModel.remove(filename: item.filename, digest: item.digest)
            } label: {
                Label("button.delete".localized, image: "trash")
            }
        }
        .tint(.themeLeah)
    }
}
