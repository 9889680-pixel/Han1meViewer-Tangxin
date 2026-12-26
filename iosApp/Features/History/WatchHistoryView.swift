import SwiftUI
import Han1meShared

struct WatchHistoryView: View {
    @StateObject private var viewModel: WatchHistoryViewModel
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    private let hidesTabBar: Bool
    private let pageTitle: String

    init(environment: SharedAppEnvironment, hidesTabBar: Bool = true, title: String = "观看历史") {
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        self.hidesTabBar = hidesTabBar
        self.pageTitle = title
        _viewModel = StateObject(wrappedValue: WatchHistoryViewModel(watchHistoryFeature: environment.watchHistoryFeature()))
    }

    var body: some View {
        Group {
            if hidesTabBar {
                page.hidesTabBarOnAppear()
            } else {
                page
            }
        }
    }

    private var page: some View {
        content
            .navigationTitle(pageTitle)
            .refreshable {
                await viewModel.refresh()
            }
            .onAppear {
                // 本地观看历史：每次切回“历史”都静默刷新，刚看过的视频会立刻出现在最上面
                viewModel.reloadOnAppear()
            }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle:
            ProgressView()
        case .loading:
            ProgressView()
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("历史记录加载失败")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    viewModel.load()
                }
                .buttonStyle(.borderedProminent)
                CloudflareVerifyButton(errorMessage: message)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let snapshot):
            if snapshot.items.isEmpty {
                ScrollView {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("暂无观看历史")
                            .font(.headline)
                        Text("打开视频详情后会自动记录到这里。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                }
            } else {
                List {
                    ForEach(snapshot.items) { item in
                        NavigationLink {
                            VideoDetailView(
                                videoCode: item.videoCode,
                                videoFeature: videoFeature,
                                commentFeature: commentFeature
                            )
                        } label: {
                            WatchHistoryRowView(item: item)
                        }
                    }
                    .onDelete { offsets in
                        let codes = offsets.map { snapshot.items[$0].videoCode }
                        viewModel.delete(videoCodes: codes)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }
}

/// 底栏「历史」Tab 根页面：只读本地观看历史数据库（WatchHistoryStore）
struct HistoryTabView: View {
    let environment: SharedAppEnvironment

    var body: some View {
        CompatibleNavigationStack {
            WatchHistoryView(environment: environment, hidesTabBar: false, title: "历史")
        }
    }
}

private struct WatchHistoryRowView: View {
    let item: WatchHistoryRow

    var body: some View {
        HStack(spacing: 12) {
            CachedRemoteImage(urlString: item.coverUrl, resizeWidth: 96)
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .lineLimit(2)
                Text(item.watchedAtText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
