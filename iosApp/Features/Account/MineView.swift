import SwiftUI
import Han1meShared

struct MineView: View {
    private let environment: SharedAppEnvironment

    init(environment: SharedAppEnvironment) {
        self.environment = environment
    }

    var body: some View {
        CompatibleNavigationStack {
            List {
                Section {
                    NavigationLink {
                        TangxinAccountView()
                    } label: {
                        MineAccountRow()
                    }
                }

                Section("主要") {
                    NavigationLink {
                        SettingsView(environment: environment)
                    } label: {
                        MineMenuRow(title: "设置", systemImage: "gearshape")
                    }
                }

                Section("我的列表") {
                    NavigationLink {
                        FavoritesView(environment: environment, hidesTabBar: true)
                    } label: {
                        MineMenuRow(title: "收藏影片", systemImage: "heart")
                    }
                }

                Section("视频") {
                    NavigationLink {
                        WatchHistoryView(environment: environment)
                    } label: {
                        MineMenuRow(title: "本地历史", systemImage: "clock")
                    }
                    NavigationLink {
                        DownloadsView(environment: environment)
                    } label: {
                        MineMenuRow(title: "下载", systemImage: "arrow.down.circle")
                    }
                }
            }
            .navigationTitle("我的")
            .logScreen("Mine")
        }
    }
}

private struct MineAccountRow: View {
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                Image(systemName: "person.crop.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .imageScale(.large)
            }
            .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text("账号")
                    .foregroundStyle(.primary)
                Text("Token 已内置，无需登录")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct MineMenuRow: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .foregroundStyle(.primary)
    }
}