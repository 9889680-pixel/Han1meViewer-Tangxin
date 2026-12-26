import Foundation

/// Mirror of the shared DownloadStore's integer state mapping.
enum DownloadState: Int {
    case queued = 0
    case downloading = 1
    case paused = 2
    case finished = 3
    case failed = 4
}

/// Swift-side view of a download row. Decoupled from the KMP `DownloadItem`
/// so SwiftUI views don't import shared types directly.
struct DownloadUIItem: Identifiable, Equatable {
    let videoCode: String
    let quality: String
    let title: String
    let coverUrl: String?
    let localPath: String
    var totalBytes: Int64
    var downloadedBytes: Int64
    var state: DownloadState
    let addedAtEpochMillis: Int64
    /// HLS (AVAssetDownloadTask) 下载进度 0...1；普通直链下载为 nil。
    var hlsProgressFraction: Double? = nil

    var id: String { "\(videoCode)|\(quality)" }

    var progress: Double {
        if let hlsProgressFraction {
            return min(1, max(0, hlsProgressFraction))
        }
        guard totalBytes > 0 else { return 0 }
        return min(1, Double(downloadedBytes) / Double(totalBytes))
    }

    var isFinished: Bool { state == .finished }

    /// Resolve dynamically inside the current app sandbox so downloads remain
    /// playable even if iOS rotates the container UUID on app updates.
    var localFileURL: URL {
        if let hlsURL = DownloadFileStore.hlsAssetURL(videoCode: videoCode, quality: quality) {
            return hlsURL
        }
        return DownloadFileStore.videoURL(videoCode: videoCode, quality: quality)
    }

    var localCoverURL: URL {
        DownloadFileStore.coverURL(videoCode: videoCode, quality: quality)
    }
}
