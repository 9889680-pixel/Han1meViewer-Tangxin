import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Owns every on-disk path and resume-data mutation used by downloads.
enum DownloadFileStore {
    private static let cachedDownloadsRoot: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    static func downloadsRoot() -> URL {
        cachedDownloadsRoot
    }

    static func videoURL(videoCode: String, quality: String) -> URL {
        downloadsRoot().appendingPathComponent("\(videoCode)_\(quality).mp4")
    }

    /// Called synchronously while URLSession still owns the temporary file.
    static func installVideo(from source: URL, response: URLResponse?, to destination: URL) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.cannotParseResponse)
        }
        // CDNs may serve a challenge or an error document with HTTP 200.
        // Some valid videos arrive as octet-stream or without a media type.
        let mime = http.mimeType?.lowercased() ?? ""
        guard !mime.hasPrefix("text/"), mime != "application/json", !mime.hasSuffix("+json"),
              mime != "application/xml", !mime.hasSuffix("+xml") else {
            throw URLError(.cannotDecodeContentData)
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw URLError(.zeroByteResource) }

        // Stage on the destination volume. POSIX rename atomically installs
        // the completed copy, including when a previous download exists.
        let staged = destination.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: staged) }
        try FileManager.default.copyItem(at: source, to: staged)
        guard rename(staged.path, destination.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    static func resumeDataURL(videoCode: String, quality: String) -> URL {
        downloadsRoot().appendingPathComponent("\(videoCode)_\(quality).resume")
    }

    static func coverURL(videoCode: String, quality: String) -> URL {
        downloadsRoot().appendingPathComponent("\(videoCode)_\(quality).cover")
    }

    static func consumeResumeData(videoCode: String, quality: String) -> Data? {
        let url = resumeDataURL(videoCode: videoCode, quality: quality)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        return data
    }

    static func saveResumeData(_ data: Data, videoCode: String, quality: String) {
        try? data.write(to: resumeDataURL(videoCode: videoCode, quality: quality), options: .atomic)
    }

    // MARK: - HLS offline assets

    private static let hlsPathsDefaultsKey = "han1me.tangxin.hls.assetPaths.v1"

    static func isHLSURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" || ext == "m3u" { return true }
        // 糖心播放地址来自 m3u8_url 字段，常见为 HLS；只有明确的直链视频后缀走普通下载。
        let progressiveExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "webm", "avi", "flv"]
        return !progressiveExtensions.contains(ext)
    }

    private static func hlsPathMap() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: hlsPathsDefaultsKey) as? [String: String]) ?? [:]
    }

    private static func saveHLSPathMap(_ map: [String: String]) {
        UserDefaults.standard.set(map, forKey: hlsPathsDefaultsKey)
    }

    /// 系统把 HLS 离线资源保存在它提供的 .movpkg 位置（不能搬走），这里只持久化
    /// 相对 App 容器的路径，容器 UUID 变化后仍可解析。
    static func recordHLSAsset(location: URL, videoCode: String, quality: String) {
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
        let fullPath = location.resolvingSymlinksInPath().path
        let stored: String
        if fullPath.hasPrefix(home + "/") {
            stored = String(fullPath.dropFirst(home.count))
        } else {
            stored = fullPath
        }
        var map = hlsPathMap()
        map["\(videoCode)|\(quality)"] = stored
        saveHLSPathMap(map)
    }

    /// 返回记录的 HLS 离线资源路径（不检查是否存在）。
    static func storedHLSAssetURL(videoCode: String, quality: String) -> URL? {
        guard let stored = hlsPathMap()["\(videoCode)|\(quality)"], !stored.isEmpty else { return nil }
        if stored.hasPrefix("/") {
            let underHome = URL(fileURLWithPath: NSHomeDirectory() + stored)
            if FileManager.default.fileExists(atPath: underHome.path) {
                return underHome
            }
            let absolute = URL(fileURLWithPath: stored)
            if FileManager.default.fileExists(atPath: absolute.path) {
                return absolute
            }
            return underHome
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(stored)
    }

    /// 已存在且可播放的 HLS 离线资源 URL。
    static func hlsAssetURL(videoCode: String, quality: String) -> URL? {
        guard let url = storedHLSAssetURL(videoCode: videoCode, quality: quality),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// 当前已记录的 HLS 离线资源路径，供缓存清理时保护，避免把已下载视频当缓存删掉。
    static func recordedHLSAssetURLs() -> [URL] {
        hlsPathMap().keys.compactMap { key in
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return hlsAssetURL(videoCode: parts[0], quality: parts[1])
        }
    }

    static func removeHLSAsset(videoCode: String, quality: String) {
        let key = "\(videoCode)|\(quality)"
        var map = hlsPathMap()
        if let stored = map.removeValue(forKey: key) {
            saveHLSPathMap(map)
            let url: URL
            if stored.hasPrefix("/") {
                let underHome = URL(fileURLWithPath: NSHomeDirectory() + stored)
                if FileManager.default.fileExists(atPath: underHome.path) {
                    url = underHome
                } else {
                    url = URL(fileURLWithPath: stored)
                }
            } else {
                url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(stored)
            }
            try? FileManager.default.removeItem(at: url)
        } else if !map.isEmpty {
            // nothing to remove
        }
    }

    static func sizeOfItem(at url: URL) -> Int64 {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        if !isDirectory.boolValue {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Int64(size)
        }
        var total: Int64 = 0
        if let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: []
        ) {
            for case let fileURL as URL in enumerator {
                guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      values.isRegularFile == true,
                      let size = values.fileSize else { continue }
                total += Int64(size)
            }
        }
        return total
    }

    static func installedVideoSize(videoCode: String, quality: String) -> Int64? {
        if let hlsURL = hlsAssetURL(videoCode: videoCode, quality: quality) {
            let size = sizeOfItem(at: hlsURL)
            if size > 0 { return size }
        }
        let mp4 = videoURL(videoCode: videoCode, quality: quality)
        if FileManager.default.fileExists(atPath: mp4.path) {
            let size = sizeOfItem(at: mp4)
            if size > 0 { return size }
        }
        return nil
    }

    static func removeFiles(videoCode: String, quality: String) {
        let urls = [
            videoURL(videoCode: videoCode, quality: quality),
            resumeDataURL(videoCode: videoCode, quality: quality),
            coverURL(videoCode: videoCode, quality: quality),
        ]
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
        removeHLSAsset(videoCode: videoCode, quality: quality)
    }
}
