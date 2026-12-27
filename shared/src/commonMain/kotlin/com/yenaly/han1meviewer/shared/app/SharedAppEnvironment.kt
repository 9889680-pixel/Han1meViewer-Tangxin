package com.yenaly.han1meviewer.shared.app

import com.yenaly.han1meviewer.shared.repository.CommentRepository
import com.yenaly.han1meviewer.shared.repository.FollowingRepository
import com.yenaly.han1meviewer.shared.repository.HomeRepository
import com.yenaly.han1meviewer.shared.repository.OnlineWatchHistoryRepository
import com.yenaly.han1meviewer.shared.repository.SearchRepository
import com.yenaly.han1meviewer.shared.repository.UserPlaylistRepository
import com.yenaly.han1meviewer.shared.repository.UserVideoListRepository
import com.yenaly.han1meviewer.shared.repository.VideoRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinBackend
import com.yenaly.han1meviewer.shared.tangxin.TangxinCommentRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinEmptyFollowingRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinEmptyOnlineWatchHistoryRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinEmptyUserPlaylistRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinEmptyUserVideoListRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinHomeRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinSearchRepository
import com.yenaly.han1meviewer.shared.tangxin.TangxinVideoRepository
import com.yenaly.han1meviewer.shared.auth.CloudflareFeature
import com.yenaly.han1meviewer.shared.auth.WebLoginFeature
import com.yenaly.han1meviewer.shared.comment.CommentFeature
import com.yenaly.han1meviewer.shared.db.DatabaseDriverFactory
import com.yenaly.han1meviewer.shared.db.createDatabase
import com.yenaly.han1meviewer.shared.following.FollowingFeature
import com.yenaly.han1meviewer.shared.history.WatchHistoryFeature
import com.yenaly.han1meviewer.shared.history.WatchHistoryStore
import com.yenaly.han1meviewer.shared.history.OnlineWatchHistoryFeature
import com.yenaly.han1meviewer.shared.download.DownloadStore
import com.yenaly.han1meviewer.shared.home.HomeFeature
import com.yenaly.han1meviewer.shared.network.createHan1meHttpClient
import com.yenaly.han1meviewer.shared.parser.KsoupHtmlParser
import com.yenaly.han1meviewer.shared.repository.HanimeNetworkDefaults
import com.yenaly.han1meviewer.shared.session.KtorCookieBridge
import com.yenaly.han1meviewer.shared.repository.KtorFollowingRepository
import com.yenaly.han1meviewer.shared.repository.KtorCommentRepository
import com.yenaly.han1meviewer.shared.repository.KtorHomeRepository
import com.yenaly.han1meviewer.shared.repository.KtorOnlineWatchHistoryRepository
import com.yenaly.han1meviewer.shared.repository.KtorSearchRepository
import com.yenaly.han1meviewer.shared.repository.KtorUserPlaylistRepository
import com.yenaly.han1meviewer.shared.repository.KtorUserVideoListRepository
import com.yenaly.han1meviewer.shared.repository.KtorVideoRepository
import com.yenaly.han1meviewer.shared.search.SearchFeature
import com.yenaly.han1meviewer.shared.search.SearchHistoryStore
import com.yenaly.han1meviewer.shared.session.SessionStore
import com.yenaly.han1meviewer.shared.session.SqlDelightSessionStore
import com.yenaly.han1meviewer.shared.model.UserVideoListType
import com.yenaly.han1meviewer.shared.preferences.PreferencesStorage
import com.yenaly.han1meviewer.shared.preferences.PreferencesStore
import com.yenaly.han1meviewer.shared.playlist.UserPlaylistFeature
import com.yenaly.han1meviewer.shared.userlist.PlaylistVideoListFeature
import com.yenaly.han1meviewer.shared.userlist.UserVideoListFeature
import com.yenaly.han1meviewer.shared.video.VideoFeature
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import io.ktor.http.Url
import kotlin.concurrent.atomics.AtomicReference
import kotlin.concurrent.atomics.ExperimentalAtomicApi

@OptIn(ExperimentalAtomicApi::class)
class SharedAppEnvironment(
    driverFactory: DatabaseDriverFactory,
    preferencesStorage: PreferencesStorage,
    baseUrl: String = "https://hanime1.me",
    homeUrl: String = baseUrl,
) {
    private val siteDomain = Url(baseUrl).host
    private val database = createDatabase(driverFactory)
    val preferencesStore = PreferencesStore(preferencesStorage)
    private val sessionStore: SessionStore = SqlDelightSessionStore(database)
    private val watchHistoryStore = WatchHistoryStore(database)
    private val downloadStore = DownloadStore(database)
    private val searchHistoryStore = SearchHistoryStore(database)
    private val videoLanguageProvider: () -> String = { preferencesStore.videoLanguage.get() }
    // 糖心Vlog 后端：原 Han1meViewer 的 HTML 解析/接口全部替换为糖心 App 接口（txapi 加密协议）
    private val tangxinBackend = TangxinBackend(primaryHost = Url(baseUrl).host, storage = preferencesStorage)
    private val homeRepository: HomeRepository = TangxinHomeRepository(tangxinBackend.api)
    private val followingRepository: FollowingRepository = TangxinEmptyFollowingRepository()
    private val searchRepository: SearchRepository = TangxinSearchRepository(tangxinBackend.api)
    private val videoRepository: VideoRepository = TangxinVideoRepository(tangxinBackend.api)
    private val commentRepository: CommentRepository = TangxinCommentRepository(tangxinBackend.api)
    private val userVideoListRepository: UserVideoListRepository = TangxinEmptyUserVideoListRepository()
    private val userPlaylistRepository: UserPlaylistRepository = TangxinEmptyUserPlaylistRepository()
    private val onlineWatchHistoryRepository: OnlineWatchHistoryRepository = TangxinEmptyOnlineWatchHistoryRepository()
    private val cachedCurrentUserId = AtomicReference<CachedCurrentUserId?>(null)
    private val currentUserIdCacheToken = AtomicReference(Any())
    private val currentUserIdLock = Mutex()

    private val cachedWebLoginFeature by lazy {
        WebLoginFeature(
            sessionStore = sessionStore,
            homeRepository = homeRepository,
            onSessionCleared = ::clearCachedCurrentUserId,
            siteDomain = siteDomain,
            captureUserIdToken = ::currentUserIdCacheTokenSnapshot,
            onUserIdResolved = ::cacheCurrentUserId,
        )
    }

    private val cachedCloudflareFeature by lazy {
        CloudflareFeature(sessionStore)
    }

    private val cachedHomeFeature by lazy {
        HomeFeature(
            repository = homeRepository,
            sessionStore = sessionStore,
            onSessionCleared = ::clearCachedCurrentUserId,
            siteDomain = siteDomain,
            searchRepository = searchRepository,
            captureUserIdToken = ::currentUserIdCacheTokenSnapshot,
            onUserIdResolved = ::cacheCurrentUserId,
        )
    }

    private val cachedFollowingFeature by lazy {
        FollowingFeature(followingRepository)
    }

    private val cachedSearchFeature by lazy {
        SearchFeature(
            repository = searchRepository,
            historyStore = searchHistoryStore,
        )
    }

    private val cachedVideoFeature by lazy {
        VideoFeature(
            repository = videoRepository,
            watchHistoryStore = watchHistoryStore,
        )
    }

    private val cachedCommentFeature by lazy {
        CommentFeature(commentRepository)
    }

    private val cachedWatchHistoryFeature by lazy {
        WatchHistoryFeature(watchHistoryStore)
    }

    private val cachedOnlineWatchHistoryFeature by lazy {
        OnlineWatchHistoryFeature(
            currentUserIdProvider = ::resolveCurrentUserId,
            historyRepository = onlineWatchHistoryRepository,
        )
    }

    private val cachedWatchLaterFeature by lazy {
        UserVideoListFeature(
            type = UserVideoListType.WatchLater,
            currentUserIdProvider = ::resolveCurrentUserId,
            listRepository = userVideoListRepository,
        )
    }

    private val cachedFavoriteVideoFeature by lazy {
        UserVideoListFeature(
            type = UserVideoListType.Favorites,
            currentUserIdProvider = ::resolveCurrentUserId,
            listRepository = userVideoListRepository,
        )
    }

    private val cachedUserPlaylistFeature by lazy {
        UserPlaylistFeature(
            currentUserIdProvider = ::resolveCurrentUserId,
            playlistRepository = userPlaylistRepository,
        )
    }

    fun webLoginFeature(): WebLoginFeature = cachedWebLoginFeature

    fun cloudflareFeature(): CloudflareFeature = cachedCloudflareFeature

    fun homeFeature(): HomeFeature = cachedHomeFeature

    fun followingFeature(): FollowingFeature = cachedFollowingFeature

    fun searchFeature(): SearchFeature = cachedSearchFeature

    fun videoFeature(): VideoFeature = cachedVideoFeature

    fun commentFeature(): CommentFeature = cachedCommentFeature

    fun watchHistoryFeature(): WatchHistoryFeature = cachedWatchHistoryFeature

    /// Direct access to the download metadata store. The iOS layer owns
    /// the actual byte transfer (foreground URLSession) and uses this
    /// store only to persist the task list / progress / state.
    fun downloadStore(): DownloadStore = downloadStore

    fun onlineWatchHistoryFeature(): OnlineWatchHistoryFeature = cachedOnlineWatchHistoryFeature

    fun watchLaterFeature(): UserVideoListFeature = cachedWatchLaterFeature

    fun favoriteVideoFeature(): UserVideoListFeature = cachedFavoriteVideoFeature

    fun userPlaylistFeature(): UserPlaylistFeature = cachedUserPlaylistFeature

    fun playlistVideoListFeature(listCode: String): PlaylistVideoListFeature {
        return PlaylistVideoListFeature(
            listCode = listCode,
            listRepository = userVideoListRepository,
        )
    }

    fun preferences(): PreferencesStore = preferencesStore

    fun clearCachedCurrentUserId() {
        currentUserIdCacheToken.store(Any())
        cachedCurrentUserId.store(null)
    }

    private fun currentUserIdCacheTokenSnapshot(): Any = currentUserIdCacheToken.load()

    private fun cacheCurrentUserId(userId: String, token: Any) {
        if (userId.isBlank() || token !== currentUserIdCacheToken.load()) return
        cachedCurrentUserId.store(CachedCurrentUserId(userId, token))
    }

    private suspend fun resolveCurrentUserId(): String? {
        cachedCurrentUserId.load()?.let { cache ->
            if (cache.token === currentUserIdCacheToken.load()) {
                return cache.userId
            }
        }
        val token = currentUserIdCacheToken.load()
        return currentUserIdLock.withLock {
            cachedCurrentUserId.load()?.let { cache ->
                if (cache.token === currentUserIdCacheToken.load()) {
                    return@withLock cache.userId
                }
            }
            homeRepository.getHomePage(requireSession = true).userId?.takeIf { token === currentUserIdCacheToken.load() }?.also { userId ->
                cachedCurrentUserId.store(CachedCurrentUserId(userId, token))
            }
        }
    }

    private data class CachedCurrentUserId(
        val userId: String,
        val token: Any,
    )
}
