import SwiftUI
import Han1meShared

/// 底栏「收藏」Tab 根页面：全部读取本地收藏（LocalFavoritesStore）
struct FavoritesTabView: View {
    let environment: SharedAppEnvironment

    var body: some View {
        CompatibleNavigationStack {
            FavoritesView(environment: environment, hidesTabBar: false)
        }
    }
}

struct FavoritesView: View {
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    private let hidesTabBar: Bool
    @ObservedObject private var store = LocalFavoritesStore.shared

    init(environment: SharedAppEnvironment, hidesTabBar: Bool = false) {
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        self.hidesTabBar = hidesTabBar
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
            .navigationTitle("收藏")
            .logScreen("Favorites")
    }

    @ViewBuilder
    private var content: some View {
        if store.items.isEmpty {
            ScrollView {
                VStack(spacing: 12) {
                    Image(systemName: "heart")
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("暂无收藏")
                        .font(.headline)
                    Text("在视频详情页点击“收藏”，会保存在本地收藏夹。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .padding(.top, 90)
            }
        } else {
            List {
                ForEach(store.items) { item in
                    NavigationLink {
                        VideoDetailView(
                            videoCode: item.videoCode,
                            videoFeature: videoFeature,
                            commentFeature: commentFeature
                        )
                    } label: {
                        FavoriteVideoRowView(item: item)
                    }
                }
                .onDelete { offsets in
                    let codes = offsets.map { store.items[$0].videoCode }
                    for code in codes {
                        store.remove(videoCode: code)
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }
}

private struct FavoriteVideoRowView: View {
    let item: FavoriteVideo

    var body: some View {
        HStack(spacing: 12) {
            CachedRemoteImage(urlString: item.coverUrl, resizeWidth: 96)
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .lineLimit(2)
                if !item.metadata.isEmpty {
                    Text(item.metadata)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
