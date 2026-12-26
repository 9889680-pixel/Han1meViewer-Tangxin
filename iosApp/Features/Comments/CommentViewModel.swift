import Foundation
import Han1meShared

@MainActor
final class CommentViewModel: ObservableObject {
    enum SortMode: String, CaseIterable, Identifiable {
        case latest
        case earliest
        case mostLikes

        var id: String { rawValue }

        var title: String {
            switch self {
            case .latest:
                return String(localized: "最新")
            case .earliest:
                return String(localized: "最早")
            case .mostLikes:
                return String(localized: "最多赞")
            }
        }
    }

    enum State {
        case idle
        case loading
        case loaded(CommentThreadScreenSnapshot)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published var sortMode: SortMode = .latest {
        didSet {
            updateSortedComments()
        }
    }
    @Published private(set) var sortedComments: [CommentRow] = []

    private let feature: CommentFeature
    private let videoCode: String
    private var loadTask: Task<Void, Never>?
    private var requestGeneration = 0

    init(feature: CommentFeature, videoCode: String) {
        self.feature = feature
        self.videoCode = videoCode
    }

    deinit {
        loadTask?.cancel()
    }

    func loadIfNeeded() {
        if case .idle = state {
            load()
        }
    }

    func load() {
        loadTask?.cancel()
        requestGeneration += 1
        let generation = requestGeneration
        state = .loading
        sortedComments = []
        loadTask = Task { [weak self] in
            await self?.loadComments(generation: generation)
        }
    }

    func refresh() async {
        loadTask?.cancel()
        requestGeneration += 1
        let generation = requestGeneration
        await loadComments(generation: generation)
    }

    private func sortedComments(for snapshot: CommentThreadScreenSnapshot) -> [CommentRow] {
        let comments = snapshot.comments
        switch sortMode {
        case .latest:
            return comments
        case .earliest:
            return Array(comments.reversed())
        case .mostLikes:
            return comments.sorted { ($0.thumbUp ?? 0) > ($1.thumbUp ?? 0) }
        }
    }

    private func updateSortedComments() {
        guard let snapshot = currentSnapshot else {
            sortedComments = []
            return
        }
        sortedComments = sortedComments(for: snapshot)
    }

    private var currentSnapshot: CommentThreadScreenSnapshot? {
        if case .loaded(let snapshot) = state {
            return snapshot
        }
        return nil
    }

    private func loadComments(generation: Int) async {
        do {
            let snapshot = try await feature.loadVideoComments(videoCode: videoCode)
            guard !Task.isCancelled, generation == requestGeneration else { return }
            let screenSnapshot = CommentThreadScreenSnapshot(snapshot)
            state = .loaded(screenSnapshot)
            sortedComments = sortedComments(for: screenSnapshot)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == requestGeneration else { return }
            state = .failed(ErrorMessage.userFriendly(error))
            sortedComments = []
        }
    }
}

struct CommentThreadScreenSnapshot {
    let comments: [CommentRow]

    init(_ snapshot: CommentThreadSnapshot) {
        let count = Int(snapshot.commentCount())
        comments = (0..<count).compactMap { index in
            guard let comment = snapshot.commentAt(index: Int32(index)) else {
                return nil
            }
            return CommentRow(comment)
        }
    }
}

struct CommentRow: Identifiable {
    let stableKey: String
    let avatarUrl: String
    let username: String
    let date: String
    let content: String
    let thumbUp: Int?

    init(_ snapshot: CommentSnapshot) {
        stableKey = snapshot.stableKey
        avatarUrl = snapshot.avatarUrl
        username = snapshot.username
        date = snapshot.date
        content = snapshot.content
        thumbUp = snapshot.thumbUp?.intValue
    }

    var id: String { stableKey }
}
