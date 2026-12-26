import SwiftUI
import UIKit
import Han1meShared

struct SearchView: View {
    @AppStorage(VideoCardGridPreference.key) private var videoGridColumns = VideoCardGridPreference.automatic
    @State private var keyword = ""
    @StateObject private var viewModel: SearchViewModel
    @Binding private var launchRequest: SearchLaunchRequest?
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    private let focusSignal: UUID
    @FocusState private var isSearchFieldFocused: Bool

    init(
        environment: SharedAppEnvironment,
        launchRequest: Binding<SearchLaunchRequest?> = .constant(nil),
        focusSignal: UUID = UUID()
    ) {
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        _launchRequest = launchRequest
        self.focusSignal = focusSignal
        _viewModel = StateObject(wrappedValue: SearchViewModel(searchFeature: environment.searchFeature()))
    }

    var body: some View {
        CompatibleNavigationStack {
            VStack(spacing: 0) {
                searchField
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("搜索")
            .logScreen("Search")
            .onAppear {
                // Settings can clear history while this tab retains its model.
                if case .idle = viewModel.state {
                    viewModel.loadHistory()
                }
                consumeLaunchRequestIfNeeded()
                requestSearchFocus()
            }
            .onValueChange(of: launchRequest?.id) { _ in
                consumeLaunchRequestIfNeeded()
            }
            .onValueChange(of: focusSignal) { _ in
                requestSearchFocus()
            }
        }
    }

    // MARK: - 搜索输入框（无筛选，点底栏搜索立即聚焦）

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)

            TextField("搜索影片、标签或作者", text: $keyword)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isSearchFieldFocused)
                .onSubmit {
                    submitSearch()
                }

            if !keyword.isEmpty {
                Button {
                    keyword = ""
                    viewModel.showHistory()
                    requestSearchFocus()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color(.systemBackground))
    }

    private func submitSearch() {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            viewModel.showHistory()
            return
        }
        viewModel.search(keyword: keyword)
    }

    /// 让搜索输入框立刻成为第一响应者并弹出键盘
    private func requestSearchFocus() {
        isSearchFieldFocused = false
        DispatchQueue.main.async {
            self.isSearchFieldFocused = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.isSearchFieldFocused = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.isSearchFieldFocused = true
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
                    viewModel.search(keyword: keyword)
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
                                    keyword = item.keyword
                                    viewModel.restoreFromHistory(item)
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

    private func consumeLaunchRequestIfNeeded() {
        guard let request = launchRequest else {
            return
        }
        keyword = ""
        if let requestKeyword = request.keyword {
            keyword = requestKeyword
            viewModel.search(keyword: requestKeyword, recordHistory: false)
        } else {
            viewModel.openHomeSection(request)
        }
        launchRequest = nil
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
                keyword = ""
                viewModel.showHistory()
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
        NavigationLink {
            VideoDetailView(
                videoCode: video.videoCode,
                videoFeature: videoFeature,
                commentFeature: commentFeature
            )
        } label: {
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