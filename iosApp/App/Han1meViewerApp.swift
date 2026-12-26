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
    @StateObject private var navigationModel = AppNavigationModel()
    @State private var deepLinkedVideo: DeepLinkedVideo?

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
            AppTabBarHost(environment: sharedEnvironment, navigationModel: navigationModel)
                .ignoresSafeArea()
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
        navigationModel.openSearch(keyword: keyword)
    }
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
