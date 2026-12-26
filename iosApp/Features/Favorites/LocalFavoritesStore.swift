import Foundation
import Combine

/// 本地收藏夹里的一个视频
struct FavoriteVideo: Codable, Identifiable, Equatable {
    let videoCode: String
    let title: String
    let coverUrl: String?
    let artistName: String?
    let views: String?
    let savedAtEpochMillis: Int64

    var id: String { videoCode }

    var metadata: String {
        [artistName, views]
            .compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            .joined(separator: " · ")
    }
}

/// 本地收藏数据（不依赖服务器 / 账号，全部存在本机 Application Support/favorites.json）
final class LocalFavoritesStore: ObservableObject {
    static let shared = LocalFavoritesStore()

    @Published private(set) var items: [FavoriteVideo] = []

    private let fileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let folder = base.appendingPathComponent("Han1meViewerTangxin", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appendingPathComponent("favorites.json")
        load()
    }

    func contains(_ videoCode: String) -> Bool {
        items.contains { $0.videoCode == videoCode }
    }

    func add(_ video: FavoriteVideo) {
        items.removeAll { $0.videoCode == video.videoCode }
        items.insert(video, at: 0)
        persist()
    }

    func remove(videoCode: String) {
        let before = items.count
        items.removeAll { $0.videoCode == videoCode }
        if items.count != before {
            persist()
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            items = []
            return
        }
        items = (try? JSONDecoder().decode([FavoriteVideo].self, from: data)) ?? []
    }

    private func persist() {
        let snapshot = items
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
