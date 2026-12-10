import SwiftUI

struct FaqView: View {
    @StateObject private var viewModel = FaqViewModel()

    @State private var currentTabIndex = 0
    @State private var articleUrl: URL?

    var body: some View {
        ThemeView {
            switch viewModel.state {
            case .loading:
                LoaderIcon()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .loaded(sections):
                VStack(spacing: 0) {
                    FolderTabHeaderView(
                        tabs: sections.indices.map { index in
                            FolderTabHeaderView.Tab(title: sections[index].title, accessibilityIdentifier: TestTags.faqTab(index))
                        },
                        currentTabIndex: $currentTabIndex
                    )

                    FolderTabContentView(items: Array(sections.indices), currentItem: currentTabIndex) { index in
                        // FolderTabContentView can hold a stale index for one transition after sections reload
                        if sections.indices.contains(index) {
                            SectionView(items: sections[index].items) { url in
                                articleUrl = url
                            }
                        }
                    }
                    .background(Color.themeLawrence.ignoresSafeArea(edges: .bottom))
                }
            case .failed:
                SyncErrorView {
                    viewModel.onRetry()
                }
            }
        }
        .navigationTitle("settings.faq".localized)
        .navigationDestination(item: $articleUrl) { url in
            MarkdownView(url: url, handleRelativeUrl: false)
                .onFirstAppear {
                    stat(page: .faq, event: .openArticle(relativeUrl: url.relativePath))
                }
        }
    }
}

extension FaqView {
    private struct SectionView: View {
        let items: [FaqViewModel.Item]
        let onSelect: (URL) -> Void

        var body: some View {
            ThemeList {
                ListForEachIdentifiable(items, showsTopDivider: false) { item in
                    row(item: item)
                }
            }
        }

        @ViewBuilder private func row(item: FaqViewModel.Item) -> some View {
            if let url = item.url {
                Cell(
                    middle: {
                        ThemeText(item.text, style: .subhead, colorStyle: .primary)
                            .multilineTextAlignment(.leading)
                    },
                    right: { Image.disclosureIcon },
                    action: {
                        onSelect(url)
                    }
                )
            } else {
                Cell(
                    middle: {
                        ThemeText(item.text, style: .subhead, colorStyle: .primary)
                            .multilineTextAlignment(.leading)
                    }
                )
            }
        }
    }
}
