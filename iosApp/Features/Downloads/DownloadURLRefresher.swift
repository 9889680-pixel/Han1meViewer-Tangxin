import Foundation
import Han1meShared

@MainActor
final class DownloadURLRefresher {
    private var videoFeature: VideoFeature?

    func configure(videoFeature: VideoFeature) {
        self.videoFeature = videoFeature
    }

    func freshURL(videoCode: String, quality: String, failedURLs: Set<String> = []) async throws -> String? {
        guard let videoFeature else { return nil }
        let snapshot = try await videoFeature.loadVideo(videoCode: videoCode)
        let sources = (0..<Int(snapshot.playbackSourceCount())).compactMap {
            snapshot.playbackSourceAt(index: Int32($0))
        }
        // 当前线路下载失败后自动换到其它还没失败过的线路（与播放失败自动换线一致）
        if let exact = sources.first(where: { $0.label == quality }),
           !failedURLs.contains(exact.url) {
            return exact.url
        }
        return sources.first(where: { !failedURLs.contains($0.url) })?.url
    }

    nonisolated static func isLinkExpiry(status: Int?, error: NSError) -> Bool {
        if let status, status == 403 || status == 404 || status == 410 {
            return true
        }
        guard error.domain == NSURLErrorDomain else { return false }
        switch error.code {
        case NSURLErrorResourceUnavailable,
             NSURLErrorFileDoesNotExist,
             NSURLErrorBadServerResponse,
             NSURLErrorTimedOut:
            return true
        default:
            return false
        }
    }
}
