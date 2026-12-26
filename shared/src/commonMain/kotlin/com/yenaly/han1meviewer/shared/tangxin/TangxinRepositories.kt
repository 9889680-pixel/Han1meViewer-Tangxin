package com.yenaly.han1meviewer.shared.tangxin

import com.yenaly.han1meviewer.shared.model.Artist
import com.yenaly.han1meviewer.shared.model.CommentPlace
import com.yenaly.han1meviewer.shared.model.CommentTargetType
import com.yenaly.han1meviewer.shared.model.DomainError
import com.yenaly.han1meviewer.shared.model.DomainException
import com.yenaly.han1meviewer.shared.model.HanimeInfo
import com.yenaly.han1meviewer.shared.model.HanimeItemType
import com.yenaly.han1meviewer.shared.model.HanimeVideo
import com.yenaly.han1meviewer.shared.model.HomePage
import com.yenaly.han1meviewer.shared.model.HomeSection
import com.yenaly.han1meviewer.shared.model.MySubscriptions
import com.yenaly.han1meviewer.shared.model.OnlineWatchHistorySort
import com.yenaly.han1meviewer.shared.model.PageResult
import com.yenaly.han1meviewer.shared.model.PlaybackSource
import com.yenaly.han1meviewer.shared.model.SearchParams
import com.yenaly.han1meviewer.shared.model.UserPlaylistPage
import com.yenaly.han1meviewer.shared.model.UserVideoListPage
import com.yenaly.han1meviewer.shared.model.UserVideoListType
import com.yenaly.han1meviewer.shared.model.VideoComment
import com.yenaly.han1meviewer.shared.model.VideoCommentPost
import com.yenaly.han1meviewer.shared.model.VideoComments
import com.yenaly.han1meviewer.shared.repository.CommentRepository
import com.yenaly.han1meviewer.shared.repository.FollowingRepository
import com.yenaly.han1meviewer.shared.repository.HomeRepository
import com.yenaly.han1meviewer.shared.repository.OnlineWatchHistoryRepository
import com.yenaly.han1meviewer.shared.repository.SearchRepository
import com.yenaly.han1meviewer.shared.repository.UserPlaylistRepository
import com.yenaly.han1meviewer.shared.repository.UserVideoListRepository
import com.yenaly.han1meviewer.shared.repository.VideoRepository
import kotlinx.coroutines.CancellationException
import kotlinx.datetime.LocalDate
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// ---------------------------------------------------------------------------
// JSON 小工具
// ---------------------------------------------------------------------------

internal fun JsonObject?.txt(key: String): String? {
    val e = this?.get(key) ?: return null
    if (e is JsonNull) return null
    val s = (e as? JsonPrimitive)?.content ?: return null
    if (s.isBlank() || s == "null") return null
    return s
}

internal fun JsonObject?.objects(key: String): List<JsonObject> =
    (this?.get(key) as? JsonArray)?.mapNotNull { it as? JsonObject } ?: emptyList()

internal fun txRowsOf(data: JsonElement?): List<JsonElement> = when (data) {
    is JsonArray -> data
    is JsonObject -> (data["data"] as? JsonArray) ?: (data["list"] as? JsonArray) ?: emptyList()
    else -> emptyList()
}

private fun actorOf(o: JsonObject): JsonObject? {
    val u = o["user_id"] ?: o["user"] ?: o["author"] ?: return null
    return when (u) {
        is JsonObject -> u.takeIf { it.txt("id") != null || it.txt("nickname") != null || it.txt("name") != null }
        is JsonArray -> u.firstOrNull() as? JsonObject
        else -> null
    }
}

private fun actorNameOf(o: JsonObject): String? {
    val a = actorOf(o)
    return a?.txt("nickname") ?: a?.txt("name") ?: a?.txt("username") ?: o.txt("nickname") ?: o.txt("author_name")
}

private fun txFmtDuration(raw: String?): String? {
    if (raw == null) return null
    if (raw.contains(":")) return raw
    val total = raw.toIntOrNull() ?: return null
    if (total <= 0) return null
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    fun p(n: Int) = if (n < 10) "0$n" else "$n"
    return if (h > 0) "$h:${p(m)}:${p(s)}" else "${p(m)}:${p(s)}"
}

private val TX_HTTP_PREFIX = Regex("^https?://", RegexOption.IGNORE_CASE)

/**
 * 与原糖心 App 播放器一致的相对地址解析：
 * 已带 http(s) 的原样返回；以 / 开头的拼到当前接口域名根；其余相对路径拼到 `https://<域名>/txapi/` 下。
 */
internal fun txNormalizeMediaUrl(raw: String, host: String = TangxinConfig.SIGN_HOST): String {
    val u = raw.trim()
    if (TX_HTTP_PREFIX.containsMatchIn(u)) return u
    val origin = "https://" + host
    return if (u.startsWith("/")) origin + u else origin + "/txapi/" + u
}

private fun txContentType(url: String): String {
    val path = url.substringBefore('?').lowercase()
    return when {
        path.endsWith(".m3u8") -> "application/vnd.apple.mpegurl"
        path.endsWith(".mp4") -> "video/mp4"
        else -> "application/vnd.apple.mpegurl"
    }
}

/** 糖心列表条目（navBlock / search 返回的 items 元素） */
internal fun txParseVideoItem(el: JsonElement): HanimeInfo? {
    val o = el as? JsonObject ?: return null
    val type = o.txt("type")
    if (type != null && type != "video") return null
    if (o.txt("link") != null || o.txt("jump") != null || o.txt("content") != null || o.txt("position_code") != null) return null
    val id = o.txt("id") ?: return null
    val title = o.txt("name") ?: o.txt("title") ?: return null
    val cover = o.txt("img") ?: o.txt("cover") ?: o.txt("cover_url") ?: o.txt("thumb")
    return HanimeInfo(
        title = title,
        videoCode = id,
        coverUrl = cover,
        detailUrl = null,
        duration = txFmtDuration(o.txt("duration")),
        views = o.txt("click") ?: o.txt("views") ?: o.txt("view_num"),
        uploadTime = o.txt("created_at") ?: o.txt("updated_at") ?: o.txt("publish_time"),
        genre = null,
        reviews = null,
        currentArtist = actorNameOf(o),
        watched = false,
        isPlaying = false,
        itemType = HanimeItemType.Normal,
    )
}

// ---------------------------------------------------------------------------
// 首页
// ---------------------------------------------------------------------------

internal class TangxinHomeRepository(private val api: TangxinApi) : HomeRepository {

    override suspend fun getHomePage(requireSession: Boolean): HomePage {
        val info = api.post("system/info", JsonPrimitive(""))
        val data = info["data"] as? JsonObject
        val channels = mutableListOf<Pair<String, String>>()
        (data?.get("movie_nav") as? JsonArray)?.forEach { el ->
            val o = el as? JsonObject ?: return@forEach
            val id = o.txt("id") ?: return@forEach
            val code = o.txt("code")
            val name = o.txt("name") ?: return@forEach
            if ((id.toIntOrNull() ?: 0) <= 0) return@forEach
            if (code == "follow") return@forEach
            channels += id to name
        }
        val list = channels.ifEmpty { FALLBACK_CHANNELS }
        val sections = mutableListOf<HomeSection>()
        for ((id, name) in list) {
            if (sections.size >= MAX_HOME_SECTIONS) break
            val nav = try {
                api.post("movie/navBlock", buildJsonObject { put("id", id.toIntOrNull() ?: 0) })
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
                continue
            }
            val secs = nav["data"] as? JsonArray ?: continue
            for (secEl in secs) {
                val sec = secEl as? JsonObject ?: continue
                val sid = sec.txt("id")?.toIntOrNull() ?: continue
                val style = sec.txt("style")?.toIntOrNull() ?: continue
                if (sid <= 0 || style <= 0) continue
                val secName = sec.txt("name") ?: continue
                val items = (sec["items"] as? JsonArray)?.mapNotNull { txParseVideoItem(it) } ?: continue
                if (items.isEmpty()) continue
                val title = "$name·$secName"
                sections += HomeSection(key = title, title = title, items = items.take(MAX_ITEMS_PER_SECTION))
                if (sections.size >= MAX_HOME_SECTIONS) break
            }
        }
        return HomePage(
            csrfToken = null,
            avatarUrl = null,
            username = null,
            banner = null,
            sections = sections,
            userId = null,
        )
    }

    private companion object {
        const val MAX_HOME_SECTIONS = 12
        const val MAX_ITEMS_PER_SECTION = 12
        val FALLBACK_CHANNELS = listOf(
            "1" to "精选",
            "2" to "最新",
            "4" to "原创",
            "7" to "网黄",
            "8" to "福利姬",
            "20" to "典藏",
            "9" to "AV",
            "21" to "国产",
        )
    }
}

// ---------------------------------------------------------------------------
// 搜索
// ---------------------------------------------------------------------------

internal class TangxinSearchRepository(private val api: TangxinApi) : SearchRepository {

    override suspend fun search(params: SearchParams, page: Int): PageResult<HanimeInfo> {
        // Han1me 的分类搜索（如首页「新番預告」）在糖心没有对应接口：无关键词时直接返回空，避免首页出现重复板块
        if (params.keyword.isBlank() && params.genre != null) {
            return PageResult(items = emptyList(), page = page, hasNext = false)
        }
        val req = buildJsonObject {
            if (params.keyword.isNotBlank()) put("keywords", params.keyword)
            put("page", page)
            put("page_size", PAGE_SIZE)
            put("order", "new")
        }
        val res = api.post("search/movie", req)
        val data = res["data"]
        val items = txRowsOf(data).mapNotNull { txParseVideoItem(it) }.distinctBy { it.videoCode }
        val lastPage = (data as? JsonObject)?.txt("last_page")?.toIntOrNull()
        val hasNext = when {
            lastPage != null -> page < lastPage
            else -> items.size >= PAGE_SIZE
        }
        return PageResult(items = items, page = page, hasNext = hasNext)
    }

    private companion object {
        const val PAGE_SIZE = 24
    }
}

// ---------------------------------------------------------------------------
// 视频详情 / 播放地址
// ---------------------------------------------------------------------------

internal class TangxinVideoRepository(private val api: TangxinApi) : VideoRepository {

    override suspend fun getVideo(videoCode: String): HanimeVideo {
        val detail = api.post(
            "movie/detail",
            buildJsonObject {
                put("id", videoCode)
                put("lid", "")
                put("referer", JsonNull)
            },
        )
        val d = detail["data"] as? JsonObject ?: throw DomainException(DomainError.Parse("详情为空"))
        val title = d.txt("name") ?: d.txt("title") ?: "未命名"
        val description = d.txt("description") ?: d.txt("content") ?: d.txt("intro")
        val tags = (d["tags"] as? JsonArray)?.mapNotNull { el ->
            (el as? JsonObject)?.txt("name") ?: (el as? JsonPrimitive)?.content?.takeIf { it.isNotBlank() && it != "null" }
        }?.filter { it.isNotBlank() } ?: emptyList()

        val rawSources = (d["play_links"] as? JsonArray)?.mapNotNull { el ->
            val o = el as? JsonObject ?: return@mapNotNull null
            val url = txNormalizeMediaUrl(o.txt("m3u8_url") ?: o.txt("url") ?: return@mapNotNull null, api.primaryHost)
            PlaybackSource(
                label = o.txt("name") ?: "线路",
                url = url,
                contentType = txContentType(url),
                isDefault = false,
            )
        } ?: emptyList()
        // 与 TangxinPlayer 一致：两条以上线路时把第 2 条排到最前作为默认线路
        val ordered = if (rawSources.size > 1) {
            val tmp = rawSources.toMutableList()
            val first = tmp[0]
            tmp[0] = tmp[1]
            tmp[1] = first
            tmp
        } else rawSources
        val sources = ordered.mapIndexed { index, source -> source.copy(isDefault = index == 0) }

        val actor = (d["actors"] as? JsonArray)?.firstOrNull() as? JsonObject
        val artistName = actor?.txt("nickname") ?: actor?.txt("name") ?: d.txt("nickname") ?: d.txt("author_name")
        val artist = artistName?.takeIf { it.isNotBlank() }?.let {
            Artist(
                name = it,
                avatarUrl = actor?.txt("headico") ?: actor?.txt("avatar") ?: actor?.txt("head") ?: "",
                genre = "",
            )
        }

        val dateText = (d.txt("created_at") ?: d.txt("updated_at") ?: d.txt("release_time"))?.take(10)
        val uploadTime: LocalDate? = dateText?.let { runCatching { LocalDate.parse(it) }.getOrNull() }

        val coverUrl = d.txt("cover") ?: d.txt("img") ?: d.txt("cover_url") ?: d.txt("thumb")
        val views = d.txt("click") ?: d.txt("views") ?: d.txt("view_num")

        val related = mutableListOf<HanimeInfo>()
        val keyword = tags.firstOrNull()
        if (!keyword.isNullOrBlank()) {
            try {
                val rel = api.post(
                    "search/movie",
                    buildJsonObject {
                        put("keywords", keyword)
                        put("page", 1)
                        put("page_size", 12)
                        put("order", "new")
                    },
                )
                related += txRowsOf(rel["data"])
                    .mapNotNull { txParseVideoItem(it) }
                    .filter { it.videoCode != videoCode }
                    .distinctBy { it.videoCode }
                    .take(12)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
            }
        }

        return HanimeVideo(
            videoCode = videoCode,
            title = title,
            coverUrl = coverUrl,
            chineseTitle = null,
            description = description,
            uploadTime = uploadTime,
            views = views,
            tags = tags,
            sources = sources,
            artist = artist,
            relatedHanimes = related,
        )
    }

    override suspend fun setFavorite(videoCode: String, userId: String?, csrfToken: String?, isFavorite: Boolean) = Unit

    override suspend fun setMyListItem(listCode: String, videoCode: String, csrfToken: String?, isSelected: Boolean) = Unit

    override suspend fun setArtistSubscription(userId: String, artistId: String, csrfToken: String?, isSubscribed: Boolean) = Unit
}

// ---------------------------------------------------------------------------
// 评论
// ---------------------------------------------------------------------------

internal class TangxinCommentRepository(private val api: TangxinApi) : CommentRepository {

    override suspend fun getComments(type: CommentTargetType, code: String): VideoComments {
        if (type != CommentTargetType.Video) return VideoComments(comments = emptyList())
        val res = api.post(
            "comment/list",
            buildJsonObject {
                put("id", code)
                put("page", 1)
            },
        )
        val comments = txRowsOf(res["data"]).mapNotNull { el ->
            val o = el as? JsonObject ?: return@mapNotNull null
            txComment(o, isChild = false)
        }
        return VideoComments(comments = comments, currentUserId = null, csrfToken = null)
    }

    override suspend fun getCommentReplies(commentId: String): VideoComments =
        VideoComments(comments = emptyList(), currentUserId = null, csrfToken = null)

    override suspend fun postComment(csrfToken: String?, currentUserId: String, targetId: String, type: CommentTargetType, text: String) {
        throw DomainException(DomainError.Unknown("糖心接口暂不支持发表评论"))
    }

    override suspend fun postReply(csrfToken: String?, replyCommentId: String, text: String) {
        throw DomainException(DomainError.Unknown("糖心接口暂不支持回复评论"))
    }

    override suspend fun likeComment(csrfToken: String?, place: CommentPlace, isPositive: Boolean, comment: VideoComment) {
        throw DomainException(DomainError.Unknown("糖心接口暂不支持点赞评论"))
    }

    override suspend fun reportComment(userId: String?, csrfToken: String?, redirectUrl: String, reportableId: String?, reportableType: String?, reason: String) {
        throw DomainException(DomainError.Unknown("糖心接口暂不支持举报评论"))
    }

    private fun txComment(o: JsonObject, isChild: Boolean): VideoComment? {
        val content = o.txt("content") ?: return null
        val toName = o.txt("to_uname")
        val text = if (!toName.isNullOrBlank()) "回复 @$toName：$content" else content
        val id = o.txt("id") ?: o.txt("comment_id") ?: "-1"
        return VideoComment(
            avatarUrl = o.txt("headico") ?: o.txt("avatar") ?: "",
            username = o.txt("nickname") ?: "用户",
            date = o.txt("created_at") ?: o.txt("time") ?: "",
            content = text,
            thumbUp = o.txt("love")?.toIntOrNull() ?: 0,
            isChildComment = isChild,
            hasMoreReplies = false,
            replyCount = o.txt("child_num")?.toIntOrNull() ?: ((o["child"] as? JsonArray)?.size ?: 0),
            id = id,
            post = VideoCommentPost(),
        )
    }
}

// ---------------------------------------------------------------------------
// 糖心暂不支持的板块（关注 / 收藏夹 / 播放列表 / 在线观看历史）：返回空数据，保证 UI 正常
// ---------------------------------------------------------------------------

internal class TangxinEmptyFollowingRepository : FollowingRepository {
    override suspend fun getSubscriptions(page: Int): MySubscriptions = MySubscriptions(
        subscriptions = emptyList(),
        subscriptionVideos = emptyList(),
        page = page,
        hasNext = false,
        authRequired = false,
    )
}

internal class TangxinEmptyUserVideoListRepository : UserVideoListRepository {
    override suspend fun getUserVideoList(userId: String, type: UserVideoListType, page: Int): UserVideoListPage =
        UserVideoListPage(items = emptyList(), listDescription = null, csrfToken = null, page = page, hasNext = false)

    override suspend fun getPlaylistVideos(listCode: String, page: Int): UserVideoListPage =
        UserVideoListPage(items = emptyList(), listDescription = null, csrfToken = null, page = page, hasNext = false)

    override suspend fun removeUserVideoListItem(userId: String, type: UserVideoListType, videoCode: String, csrfToken: String?) = Unit

    override suspend fun addToMyList(listCode: String, videoCode: String, isChecked: Boolean, csrfToken: String?) = Unit
}

internal class TangxinEmptyUserPlaylistRepository : UserPlaylistRepository {
    override suspend fun getPlaylists(userId: String, page: Int): UserPlaylistPage =
        UserPlaylistPage(playlists = emptyList(), csrfToken = null, page = page, hasNext = false)

    override suspend fun createPlaylist(csrfToken: String?, videoCode: String, title: String, description: String) = Unit

    override suspend fun modifyPlaylist(listCode: String, title: String, description: String, delete: Boolean, csrfToken: String?) = Unit
}

internal class TangxinEmptyOnlineWatchHistoryRepository : OnlineWatchHistoryRepository {
    override suspend fun getHistories(userId: String, sort: OnlineWatchHistorySort, page: Int): UserVideoListPage =
        UserVideoListPage(items = emptyList(), listDescription = null, csrfToken = null, page = page, hasNext = false)

    override suspend fun removeHistoryItem(videoCode: String, csrfToken: String?) = Unit
}
