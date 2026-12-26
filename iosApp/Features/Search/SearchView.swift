import SwiftUI
import Han1meShared

/// SwiftUI content hosted inside `SearchHostController`'s UIKit navigation
/// controller. The search text field itself is the native `UISearchController`
/// search bar (Aidoku-style) so tapping the iOS 26 search tab expands the tab
/// bar, focuses the field and brings up the keyboard immediately.
struct SearchContentView: View {
    @AppStorage(VideoCardGridPreference.key) private var videoGridColumns = VideoCardGridPreference.automatic
    @StateObject private var viewModel: SearchViewModel
    @ObservedObject private var pageModel: SearchPageModel
    @ObservedObject private var navigationModel: AppNavigationModel
    @State private var path = NavigationPath()
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    private let onNavigationDepthChange: (Bool) -> Void

    init(
        environment: SharedAppEnvironment,
        pageModel: SearchPageModel,
        navigationModel: AppNavigationModel,
        onNavigationDepthChange: @escaping (Bool) -> Void
    ) {
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        self.onNavigationDepthChange = onNavigationDepthChange
        _pageModel = ObservedObject(wrappedValue: pageModel)
        _navigationModel = ObservedObject(wrappedValue: navigationModel)
        _viewModel = StateObject(wrappedValue: SearchViewModel(searchFeature: environment.searchFeature()))
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Outer UIKit navigation bar owns the title and search field;
                // hide the inner SwiftUI navigation bar on the search root.
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: SearchRoute.self) { route in
                    switch route {
                    case .video(let videoCode):
                        VideoDetailView(
                            videoCode: videoCode,
                            videoFeature: videoFeature,
                            commentFeature: commentFeature
                        )
                    }
                }
        }
        .logScreen("Search")
        .onAppear {
            // Settings can clear history while this tab retains its model.
            if case .idle = viewModel.state {
                viewModel.loadHistory()
            }
            consumeLaunchRequestIfNeeded()
        }
        .onValueChange(of: pageModel.submitToken) { _ in
            performSearch()
        }
        .onValueChange(of: pageModel.historyToken) { _ in
            viewModel.showHistory()
        }
        .onValueChange(of: pageModel.popToken) { _ in
            popToRoot()
        }
        .onValueChange(of: pageModel.keyword) { newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if case .idle = viewModel.state {
                    // Already showing history.
                } else {
                    viewModel.showHistory()
                }
            }
        }
        .onValueChange(of: navigationModel.searchLaunchRequest?.id) { _ in
            consumeLaunchRequestIfNeeded()
        }
        .onValueChange(of: path.count) { newCount in
            onNavigationDepthChange(newCount > 0)
        }
    }

    private func performSearch() {
        let trimmed = pageModel.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            viewModel.showHistory()
            return
        }
        viewModel.search(keyword: pageModel.keyword)
    }

    private func popToRoot() {
        guard !path.isEmpty else { return }
        path = NavigationPath()
        onNavigationDepthChange(false)
    }

    private func consumeLaunchRequestIfNeeded() {
        guard let request = navigationModel.searchLaunchRequest else {
            return
        }
        navigationModel.searchLaunchRequest = nil
        if let requestKeyword = request.keyword {
            pageModel.setKeyword(requestKeyword)
            viewModel.search(keyword: requestKeyword, recordHistory: false)
        } else {
            pageModel.setKeyword("")
            viewModel.openHomeSection(request)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle:
            idleContent
        case .loading:
            VStack {
                Spacer()
                ProgressView()
                Spacer()
            }
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("搜索失败")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    viewModel.search(keyword: pageModel.keyword)
                }
                .buttonStyle(.borderedProminent)
                CloudflareVerifyButton(errorMessage: message)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let snapshot), .loadingMore(let snapshot):
            if VideoCardGridPreference.requestedCount(videoGridColumns) != nil {
                resultGrid(snapshot: snapshot)
            } else {
                resultList(snapshot: snapshot)
            }
        }
    }

    private var idleContent: some View {
        Group {
            if viewModel.history.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("暂无搜索历史")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("搜索历史")
                                .font(.title2.weight(.bold))
                            Spacer()
                            Button("清空") {
                                viewModel.clearHistory()
                            }
                            .font(.caption)
                        }

                        VStack(spacing: 0) {
                            ForEach(viewModel.history) { item in
                                Button {
                                    pageModel.setKeyword(item.keyword)
                                    pageModel.submit()
                                } label: {
                                    HStack {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .foregroundStyle(.secondary)
                                        Text(item.title)
                                            .font(.body)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.vertical, 13)
                                }
                                if item.id != viewModel.history.last?.id {
                                    Divider()
                                        .padding(.leading, 28)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 18)
                }
                .scrollDismissesKeyboard(.immediately)
                .background(Color(.systemBackground))
            }
        }
    }

    private func resultList(snapshot: SearchScreenSnapshot) -> some View {
        List {
            Section {
                if snapshot.results.isEmpty {
                    Text("没有找到结果。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.results) { video in
                        resultLink(video) {
                            SearchResultRow(video: video, coverLayout: resultCoverLayout)
                        }
                    }
                    searchFooter(snapshot: snapshot)
                }
            } header: {
                resultHeading
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable {
            // Refresh in place (keeps the current results visible and
            // re-runs with the active keyword) instead of search(),
            // which goes through load() → state=.loading and blanks the list
            // to a spinner.
            await viewModel.refresh()
        }
        .listStyle(.insetGrouped)
    }

    private func resultGrid(snapshot: SearchScreenSnapshot) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                resultHeading
                if snapshot.results.isEmpty {
                    Text("没有找到结果。")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VideoCardGrid(defaultColumns: [GridItem(.adaptive(minimum: 160), spacing: 12)]) {
                        ForEach(snapshot.results) { video in
                            resultLink(video) {
                                SearchVideoCard(video: video, coverLayout: resultCoverLayout)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    searchFooter(snapshot: snapshot)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Color(.systemGroupedBackground))
        .refreshable { await viewModel.refresh() }
    }

    /// 糖心封面都是横图
    private var resultCoverLayout: VideoCoverLayout {
        .landscape
    }

    private var resultHeading: some View {
        HStack {
            Text("结果")
            Spacer()
            Button {
                pageModel.setKeyword("")
                pageModel.showHistory()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回搜索历史")
            .foregroundStyle(.secondary)
        }
    }

    private func resultLink<Label: View>(
        _ video: SearchVideoRow,
        @ViewBuilder label: @escaping () -> Label
    ) -> some View {
        NavigationLink(value: SearchRoute.video(code: video.videoCode)) {
            label()
        }
        .onAppear {
            viewModel.loadMoreIfNeeded(currentItemID: video.id)
        }
    }

    @ViewBuilder
    private func searchFooter(snapshot: SearchScreenSnapshot) -> some View {
        PaginationFooterView(
            isLoadingMore: {
                if case .loadingMore = viewModel.state { return true }
                return false
            }(),
            hasNext: snapshot.hasNext,
            loadMoreError: snapshot.loadMoreError,
            isEmpty: snapshot.results.isEmpty,
            onRetry: {
                viewModel.loadMoreIfNeeded(currentItemID: snapshot.results.last?.id)
            }
        )
    }
}

enum SearchRoute: Hashable {
    case video(code: String)
}
