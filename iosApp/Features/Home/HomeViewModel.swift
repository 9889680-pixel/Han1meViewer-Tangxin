import Combine
import Foundation
import Han1meShared
import Nuke

@MainActor
final class HomeViewModel: ObservableObject {
    enum State {
        case idle
        case loading
        case loaded(HomeScreenSnapshot)
        case failed(message: String, isIPBlocked: Bool)
    }

    @Published private(set) var state: State = .idle

    private let homeFeature: HomeFeature
    private let imagePrefetcher = ImagePrefetcher(destination: .memoryCache)
    private var loadTask: Task<Void, Never>?
    private var loadGeneration = 0

    init(homeFeature: HomeFeature) {
        self.homeFeature = homeFeature
    }

    deinit {
        loadTask?.cancel()
        imagePrefetcher.stopPrefetching()
    }

    func loadIfNeeded() {
        switch state {
        case .idle, .failed:
            load()
        case .loading, .loaded:
            return
        }
    }

    func load() {
        let generation = beginLoad()
        state = .loading
        loadTask = Task { [weak self] in
            await self?.loadHome(generation: generation)
        }
    }

    func refresh() async {
        let generation = beginLoad()
        await loadHome(generation: generation)
    }

    private func beginLoad() -> Int {
        loadTask?.cancel()
        loadGeneration += 1
        return loadGeneration
    }

    private func loadHome(generation: Int) async {
        do {
            let snapshot = try await self.homeFeature.loadHome()
            guard !Task.isCancelled, generation == loadGeneration else { return }
            let home = HomeScreenSnapshot(snapshot)
            state = .loaded(home)
            prefetchInitialCovers(for: home)
        } catch is CancellationError {
            if generation == loadGeneration, case .loading = state {
                state = .idle
            }
            return
        } catch {
            guard !Task.isCancelled, generation == loadGeneration else { return }
            state = .failed(
                message: ErrorMessage.userFriendly(error),
                isIPBlocked: DomainErrorCode.isIPBlocked(error)
            )
        }
    }

    private func prefetchInitialCovers(for home: HomeScreenSnapshot) {
        var requests: [ImageRequest] = []
        if let bannerUrl = home.banner?.imageUrl.flatMap(URL.init(string:)) {
            requests.append(ImageRequest(url: bannerUrl, processors: [.resize(width: 440)]))
        }
        let defaultCoverWidth = VideoCardLayoutMetrics.defaultHomeCoverWidth
        for section in home.sections.prefix(3) {
            for video in section.videos.prefix(6) {
                if let url = video.coverUrl.flatMap(URL.init(string:)) {
                    requests.append(ImageRequest(url: url, processors: [.resize(width: defaultCoverWidth)]))
                }
            }
        }
        guard !requests.isEmpty else { return }
        imagePrefetcher.startPrefetching(with: requests)
    }

}

struct HomeScreenSnapshot: Equatable {
    let banner: HomeBannerRow?
    var sections: [HomeSectionRow]

    init(_ snapshot: HomeFeedSnapshot) {
        if let title = snapshot.bannerTitle {
            banner = HomeBannerRow(
                title: title,
                description: snapshot.bannerDescription,
                imageUrl: snapshot.bannerImageUrl,
                videoCode: snapshot.bannerVideoCode
            )
        } else {
            banner = nil
        }

        let sectionCount = Int(snapshot.homeSectionCount())
        sections = (0..<sectionCount).compactMap { sectionIndex -> HomeSectionRow? in
            guard let section = snapshot.homeSectionAt(index: Int32(sectionIndex)) else {
                return nil
            }

            return HomeSectionRow(section)
        }
    }
}

struct HomeBannerRow: Equatable {
    let title: String
    let description: String?
    let imageUrl: String?
    let videoCode: String?

    var canOpenVideo: Bool {
        videoCode?.isEmpty == false
    }
}

struct HomeSectionRow: Identifiable, Equatable {
    let key: String
    let title: String
    let videos: [HomeVideoRow]

    var id: String { key }

    init?(_ snapshot: HomeSectionSnapshot) {
        key = snapshot.key
        title = snapshot.key
        videos = (0..<Int(snapshot.videoCount())).compactMap { index in
            guard let video = snapshot.videoAt(index: Int32(index)) else { return nil }
            return HomeVideoRow(
                videoCode: video.videoCode,
                title: video.title,
                coverUrl: video.coverUrl,
                duration: video.duration,
                views: video.views,
                uploadTime: video.uploadTime,
                artist: video.artist,
                reviews: video.reviews
            )
        }
        guard !videos.isEmpty else { return nil }
    }


}

struct HomeVideoRow: Identifiable, Equatable {
    let videoCode: String
    let title: String
    let coverUrl: String?
    let duration: String?
    let views: String?
    let uploadTime: String?
    let artist: String?
    let reviews: String?

    var id: String { videoCode }

    var footerMetadata: String {
        [reviews, uploadTime]
            .compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            .joined(separator: " · ")
    }
}
