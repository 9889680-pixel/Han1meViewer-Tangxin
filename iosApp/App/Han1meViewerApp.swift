import SwiftUI
import UIKit
import Han1meShared
import Nuke

@main
struct Han1meViewerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let sharedEnvironment = SharedAppEnvironment(
        driverFactory: DatabaseDriverFactory(),
        preferencesStorage: IosPreferencesStorage(),
        baseUrl: AppDomain.currentBaseURL,
        homeUrl: AppDomain.currentHomeURL
    )
    @StateObject private var homeTabBarVisibility = TabBarVisibilityController()
    @StateObject private var historyTabBarVisibility = TabBarVisibilityController()
    @StateObject private var favoritesTabBarVisibility = TabBarVisibilityController()
    @StateObject private var mineTabBarVisibility = TabBarVisibilityController()
    @StateObject private var searchTabBarVisibility = TabBarVisibilityController()
    @State private var selectedTab: MainTab = .home
    @State private var searchLaunchRequest: SearchLaunchRequest?
    @State private var deepLinkedVideo: DeepLinkedVideo?
    /// 每次点底栏搜索按钮都换一个新值，SearchView 收到后立刻聚焦输入框弹出键盘
    @State private var searchFocusSignal = UUID()
    /// Per-tab "pop to root" signal. Tapping ANY tab — including the
    /// currently selected one — bumps that tab's signal, which a hidden
    /// helper (PopToRootOnSignal) inside that tab observes and uses to
    /// pop the enclosing UINavigationController back to its root view
    /// controller. Pushed sub-pages (e.g. VideoDetailView) are deinit'd
    /// and their resources released; the tab's root view itself is NOT
    /// rebuilt.
    @State private var homeTabPopSignal = UUID()
    @State private var historyTabPopSignal = UUID()
    @State private var favoritesTabPopSignal = UUID()
    @State private var mineTabPopSignal = UUID()
    @State private var searchTabPopSignal = UUID()

    /// Binding wrapper around `selectedTab`. SwiftUI calls `.set` even
    /// when the user taps the already-selected tab, so we use this to
    /// detect every tab-tap and bump that tab's pop signal regardless
    /// of whether selection actually changed.
    private var tabSelection: Binding<MainTab> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                bumpPopSignal(for: newValue)
                selectedTab = newValue
            }
        )
    }

    private func bumpPopSignal(for tab: MainTab) {
        switch tab {
        case .home:      homeTabPopSignal = UUID()
        case .history:   historyTabPopSignal = UUID()
        case .favorites: favoritesTabPopSignal = UUID()
        case .mine:      mineTabPopSignal = UUID()
        case .search:
            searchFocusSignal = UUID()
            if #unavailable(iOS 26.0) {
                searchTabPopSignal = UUID()
            }
        }
    }

    init() {
        CrashReporter.install()
        Self.configureImagePipeline()
    }

    private static func configureImagePipeline() {
        var config = ImagePipeline.Configuration.withDataCache(
            name: "com.github.kean.Nuke.Cache",
            sizeLimit: 200 * 1024 * 1024
        )
        let imageCache = ImageCache.shared
        imageCache.costLimit = 100 * 1024 * 1024
        imageCache.countLimit = 250
        config.imageCache = imageCache
        config.isDecompressionEnabled = true
        config.isTaskCoalescingEnabled = true
        // 糖心封面 .bnc 为 AES-ECB 加密图，在 DataLoader 层解密后再解码
        config.dataLoader = TangxinImageDataLoader()
        ImagePipeline.shared = ImagePipeline(configuration: config)
    }

    var body: some Scene {
        WindowGroup {
            rootView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Paint the entire scene, but let controls respect its safe areas.
                .background(Color(uiColor: .systemBackground).ignoresSafeArea())
                .environment(\.searchFeature, sharedEnvironment.searchFeature())
                .onAppear {
                    DownloadManager.shared.configure(environment: sharedEnvironment)
                    AppLogger.log("app launched ios=\(UIDevice.current.systemVersion)")
                }
                .onReceive(NotificationCenter.default.publisher(for: SearchNavigationCenter.requestNotification)) { notification in
                    if let keyword = notification.userInfo?[SearchNavigationCenter.keywordKey] as? String {
                        openSearch(keyword: keyword)
                    }
                }
                .onOpenURL { url in
                    handleDeepLink(url)
                }
                .sheet(item: $deepLinkedVideo) { item in
                    CompatibleNavigationStack {
                        VideoDetailView(
                            videoCode: item.videoCode,
                            videoFeature: sharedEnvironment.videoFeature(),
                            commentFeature: sharedEnvironment.commentFeature()
                        )
                    }
                    .environment(\.tabBarVisibility, nil)
                    .presentationDragIndicator(.visible)
                }
                .modifier(
                    CloudflareChallengePresenter(
                        cloudflareFeature: sharedEnvironment.cloudflareFeature()
                    )
                )
        }
    }

    @ViewBuilder
    private var rootView: some View {
        if #available(iOS 26.0, *) {
            modernTabView
        } else {
            legacyTabView
        }
    }

    @available(iOS 26.0, *)
    private var modernTabView: some View {
        TabView(selection: tabSelection) {
            Tab("首页", systemImage: "house.fill", value: MainTab.home) {
                HomeView(environment: sharedEnvironment)
                    .environment(\.tabBarVisibility, homeTabBarVisibility)
                    .popsToRootWhen(signal: homeTabPopSignal)
            }

            Tab("历史", systemImage: "clock.fill", value: MainTab.history) {
                HistoryTabView(environment: sharedEnvironment)
                    .environment(\.tabBarVisibility, historyTabBarVisibility)
                    .popsToRootWhen(signal: historyTabPopSignal)
            }

            Tab("收藏", systemImage: "heart.fill", value: MainTab.favorites) {
                FavoritesTabView(environment: sharedEnvironment)
                    .environment(\.tabBarVisibility, favoritesTabBarVisibility)
                    .popsToRootWhen(signal: favoritesTabPopSignal)
            }

            Tab("我的", systemImage: "person.crop.circle.fill", value: MainTab.mine) {
                MineView(environment: sharedEnvironment)
                    .environment(\.tabBarVisibility, mineTabBarVisibility)
                    .popsToRootWhen(signal: mineTabPopSignal)
            }

            // iOS 26 原生行为：role 为 .search 的 Tab 会显示成底栏右侧独立的圆形搜索按钮，
            // 与首页/历史/收藏/我的胶囊标签并排（对齐参考布局）。
            Tab("搜索", systemImage: "magnifyingglass", value: MainTab.search, role: .search) {
                // NOTE: no .popsToRootWhen here. The PopToRootOnSignal helper
                // is a .background(UIViewControllerRepresentable) which, on the
                // iOS 26 search-role tab, disrupts the system's integrated
                // search-field layout (the search box renders wrong).
                SearchView(
                    environment: sharedEnvironment,
                    launchRequest: $searchLaunchRequest,
                    focusSignal: searchFocusSignal
                )
                .environment(\.tabBarVisibility, searchTabBarVisibility)
            }
        }
        .tint(.red)
        // Keep the tab bar fully expanded while scrolling (do NOT collapse
        // it into the minimized pill on scroll-down) per user preference.
        .tabBarMinimizeBehavior(.never)
    }

    private var legacyTabView: some View {
        TabView(selection: tabSelection) {
            HomeView(environment: sharedEnvironment)
                .environment(\.tabBarVisibility, homeTabBarVisibility)
                .popsToRootWhen(signal: homeTabPopSignal)
                .tabItem {
                    Label("首页", systemImage: "house")
                }
                .tag(MainTab.home)

            HistoryTabView(environment: sharedEnvironment)
                .environment(\.tabBarVisibility, historyTabBarVisibility)
                .popsToRootWhen(signal: historyTabPopSignal)
                .tabItem {
                    Label("历史", systemImage: "clock")
                }
                .tag(MainTab.history)

            FavoritesTabView(environment: sharedEnvironment)
                .environment(\.tabBarVisibility, favoritesTabBarVisibility)
                .popsToRootWhen(signal: favoritesTabPopSignal)
                .tabItem {
                    Label("收藏", systemImage: "heart")
                }
                .tag(MainTab.favorites)

            MineView(environment: sharedEnvironment)
                .environment(\.tabBarVisibility, mineTabBarVisibility)
                .popsToRootWhen(signal: mineTabPopSignal)
                .tabItem {
                    Label("我的", systemImage: "person.crop.circle")
                }
                .tag(MainTab.mine)

            SearchView(
                environment: sharedEnvironment,
                launchRequest: $searchLaunchRequest,
                focusSignal: searchFocusSignal
            )
            .environment(\.tabBarVisibility, searchTabBarVisibility)
            .popsToRootWhen(signal: searchTabPopSignal)
            .tabItem {
                Label("搜索", systemImage: "magnifyingglass")
            }
            .tag(MainTab.search)
        }
        .tint(.red)
    }

    private func handleDeepLink(_ url: URL) {
        if let videoCode = DeepLinkParser.videoCode(from: url) {
            deepLinkedVideo = DeepLinkedVideo(videoCode: videoCode)
            return
        }

        if let keyword = DeepLinkParser.searchKeyword(from: url) {
            openSearch(keyword: keyword)
        }
    }

    private func openSearch(keyword: String) {
        searchLaunchRequest = SearchLaunchRequest(sectionKey: "keyword", sectionTitle: keyword, keyword: keyword)
        searchFocusSignal = UUID()
        selectedTab = .search
    }
}

private enum MainTab: Hashable {
    case home
    case history
    case favorites
    case mine
    case search
}

private struct DeepLinkedVideo: Identifiable {
    let videoCode: String

    var id: String { videoCode }
}

private enum DeepLinkParser {
    static func videoCode(from url: URL) -> String? {
        if let queryVideoCode = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "v" || $0.name == "video" || $0.name == "videoCode" })?
            .value?
            .trimmedNonEmpty {
            return queryVideoCode
        }

        let pathParts = url.pathComponents.filter { $0 != "/" }
        if let markerIndex = pathParts.firstIndex(where: { ["watch", "videos", "video"].contains($0.lowercased()) }),
           pathParts.indices.contains(markerIndex + 1) {
            return pathParts[markerIndex + 1].trimmedNonEmpty
        }

        if ["han1me", "hanimeviewer"].contains(url.scheme?.lowercased() ?? ""),
           let host = url.host?.trimmedNonEmpty {
            if host.allSatisfy({ $0.isNumber }) {
                return host
            }
            if ["watch", "videos", "video"].contains(host.lowercased()) {
                return pathParts.first?.trimmedNonEmpty
            }
        }

        return nil
    }

    static func searchKeyword(from url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "q" || $0.name == "keyword" || $0.name == "search" })?
            .value?
            .trimmedNonEmpty
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
