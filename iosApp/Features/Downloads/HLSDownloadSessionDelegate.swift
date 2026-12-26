import AVFoundation
import Foundation

/// Delegate for `AVAssetDownloadURLSession` (HLS offline downloads).
/// Runs on the session's private delegate queue and forwards all UI / store
/// mutations to the main-actor `DownloadManager`.
final class HLSDownloadSessionDelegate: NSObject, AVAssetDownloadDelegate {
    private weak var manager: DownloadManager?
    /// taskIdentifier -> system-provided offline asset (.movpkg) location.
    private var locations: [Int: URL] = [:]
    private var lastProgressDispatch: [Int: CFAbsoluteTime] = [:]
    private static let progressDispatchInterval: CFAbsoluteTime = 0.25

    init(manager: DownloadManager) {
        self.manager = manager
    }

    func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didLoad timeRange: CMTimeRange,
        totalTimeRangesLoaded loadedTimeRanges: [NSValue],
        timeRangeExpectedToLoad: CMTimeRange
    ) {
        guard let key = assetDownloadTask.taskDescription else { return }
        let taskID = assetDownloadTask.taskIdentifier
        let now = CFAbsoluteTimeGetCurrent()
        if let previous = lastProgressDispatch[taskID],
           now - previous < Self.progressDispatchInterval {
            return
        }
        lastProgressDispatch[taskID] = now

        let expected = timeRangeExpectedToLoad.duration.seconds
        let loaded = loadedTimeRanges.reduce(0.0) { partial, value in
            partial + value.timeRangeValue.duration.seconds
        }
        let fraction: Double
        if expected > 0, expected.isFinite {
            fraction = min(1, max(0, loaded / expected))
        } else {
            fraction = Double(assetDownloadTask.progress.fractionCompleted)
        }
        Task { @MainActor [weak manager] in
            manager?.handleHLSProgress(key: key, taskIdentifier: taskID, fraction: fraction)
        }
    }

    @available(iOS 18.0, *)
    func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        willDownloadTo location: URL
    ) {
        locations[assetDownloadTask.taskIdentifier] = location
    }

    func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        locations[assetDownloadTask.taskIdentifier] = location
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lastProgressDispatch.removeValue(forKey: task.taskIdentifier)
        guard let key = task.taskDescription else { return }
        let taskID = task.taskIdentifier
        let location = locations.removeValue(forKey: task.taskIdentifier)
        Task { @MainActor [weak manager] in
            manager?.handleHLSCompletion(
                key: key,
                taskIdentifier: taskID,
                location: location,
                error: error
            )
        }
    }
}
