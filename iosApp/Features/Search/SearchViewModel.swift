import Foundation
import Han1meShared

@MainActor
final class SearchViewModel: PaginatedViewModel<SearchScreenSnapshot> {
    @Published private(set) var history: [SearchHistoryRow] = []

    private let searchFeature: SearchFeature
    private var currentKeyword = ""
    private var currentRecordHistory = false
    private var currentSearchScope = SearchScope.videos

    private enum SearchScope {
        case videos
        case artist
        case subscribedArtist
    }

    init(searchFeature: SearchFeature) {
        self.searchFeature = searchFeature
    }

    private var historyTask: Task<Void, Never>?

    deinit {
        historyTask?.cancel()
    }

    override func load() {
        currentRecordHistory = false
        super.load()
    }

    func loadHistory() {
        historyTask?.cancel()
        let feature = searchFeature
        historyTask = Task { [weak self] in
            let rows = await Task.detached(priority: .userInitiated) { () -> [SearchHistoryRow] in
                let snapshot = feature.recentHistory(limit: 12)
                let count = Int(snapshot.itemCount())
                return (0..<count).compactMap { index in
                    guard let item = snapshot.itemAt(index: Int32(index)) else {
                        return nil
                    }
                    let keyword = item.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !keyword.isEmpty else { return nil }
                    return SearchHistoryRow(
                        keyword: keyword,
                        filterSummary: item.filterSummary,
                        filterData: item.filterData
                    )
                }
            }.value
            guard !Task.isCancelled, let self else { return }
            self.history = rows
        }
    }

    func clearHistory() {
        historyTask?.cancel()
        history = []
        let feature = searchFeature
        historyTask = Task.detached(priority: .utility) {
            _ = feature.clearHistory()
        }
    }

    func showHistory() {
        loadHistory()
        currentKeyword = ""
        currentRecordHistory = false
        currentSearchScope = .videos
        resetPaginationToIdle()
    }

    func restoreFromHistory(_ item: SearchHistoryRow) {
        search(keyword: item.keyword)
    }

    func search(keyword: String, recordHistory: Bool = true) {
        let trimmedKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        currentKeyword = trimmedKeyword
        currentRecordHistory = recordHistory
        currentSearchScope = .videos
        AppLogger.log("search keyword length=\(trimmedKeyword.count)")
        super.load()
    }

    func searchArtist(_ artistName: String) {
        let trimmedArtistName = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        currentKeyword = trimmedArtistName
        currentRecordHistory = false
        currentSearchScope = .artist
        AppLogger.log("search artist")
        super.load()
    }

    func searchSubscribedArtist(_ artistName: String) {
        let trimmedArtistName = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        currentKeyword = trimmedArtistName
        currentRecordHistory = false
        currentSearchScope = .subscribedArtist
        AppLogger.log("search subscribed artist")
        super.load()
    }

    /// 首页栏目“更多”：糖心没有对应的筛选条件，直接按“最新”列表拉取
    func openHomeSection(_ request: SearchLaunchRequest) {
        search(keyword: "", recordHistory: false)
    }

    override func fetchPage(page: Int32, appendingTo existingSnapshot: SearchScreenSnapshot?) async throws -> SearchScreenSnapshot {
        let snapshot: SearchSnapshot
        switch currentSearchScope {
        case .artist:
            snapshot = try await searchFeature.searchArtist(keyword: currentKeyword, page: page)
        case .subscribedArtist:
            snapshot = try await searchFeature.searchSubscribedArtist(keyword: currentKeyword, page: page)
        case .videos:
            // 只按关键词搜索：筛选（类型/排序/标签/品牌等）功能已去掉
            snapshot = try await searchFeature.searchAdvanced(
                keyword: currentKeyword,
                genre: nil,
                sort: nil,
                broad: false,
                releaseDate: nil,
                duration: nil,
                tags: "",
                brands: "",
                filterSummary: "",
                filterData: "",
                page: page,
                recordHistory: currentRecordHistory && page == 1
            )
        }
        try Task.checkCancellation()
        let screenSnapshot = SearchScreenSnapshot(snapshot, appendingTo: existingSnapshot)
        if currentRecordHistory && page == 1 {
            loadHistory()
        }
        return screenSnapshot
    }
}

struct SearchHistoryRow: Identifiable, Hashable {
    let keyword: String
    let filterSummary: String
    let filterData: String

    var id: String { keyword }

    var title: String {
        keyword
    }
}

struct SearchScreenSnapshot: PaginatedSnapshot {
    let results: [SearchVideoRow]
    let page: Int32
    let hasNext: Bool
    let loadMoreError: String?

    var lastItemID: String? { results.last?.id }

    init(_ snapshot: SearchSnapshot, appendingTo existingSnapshot: SearchScreenSnapshot? = nil) {
        let count = Int(snapshot.itemCount())
        let newResults: [SearchVideoRow] = (0..<count).compactMap { index in
            guard let item = snapshot.itemAt(index: Int32(index)) else {
                return nil
            }
            return SearchVideoRow(
                videoCode: item.videoCode,
                title: item.title,
                coverUrl: item.coverUrl,
                duration: item.duration,
                views: item.views,
                uploadTime: item.uploadTime,
                artist: item.artist
            )
        }
        results = mergeByIdentifiable(existingSnapshot?.results ?? [], with: newResults)
        page = snapshot.page
        hasNext = snapshot.hasNext
        loadMoreError = nil
    }

    private init(results: [SearchVideoRow], page: Int32, hasNext: Bool, loadMoreError: String?) {
        self.results = results
        self.page = page
        self.hasNext = hasNext
        self.loadMoreError = loadMoreError
    }

    func withLoadMoreError(_ message: String) -> SearchScreenSnapshot {
        SearchScreenSnapshot(
            results: results,
            page: page,
            hasNext: hasNext,
            loadMoreError: message
        )
    }
}

struct SearchVideoRow: Identifiable {
    let videoCode: String
    let title: String
    let coverUrl: String?
    let duration: String?
    let views: String?
    let uploadTime: String?
    let artist: String?

    var id: String { videoCode }

    var metadata: String {
        [artist, uploadTime, duration, views]
            .compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            .joined(separator: " · ")
    }
}
