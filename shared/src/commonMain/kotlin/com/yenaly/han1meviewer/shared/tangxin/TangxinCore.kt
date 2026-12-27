package com.yenaly.han1meviewer.shared.tangxin

import com.yenaly.han1meviewer.shared.model.DomainError
import com.yenaly.han1meviewer.shared.model.DomainException
import com.yenaly.han1meviewer.shared.preferences.PreferencesStorage
import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.timeout
import io.ktor.client.request.get
import io.ktor.client.request.header
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.HttpHeaders
import io.ktor.http.isSuccess
import kotlin.io.encoding.Base64
import kotlin.io.encoding.ExperimentalEncodingApi
import kotlin.time.Clock
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.random.Random

/** 糖心Vlog App 接口常量（与验证可用的 TangxinPlayer 客户端一致） */
internal object TangxinConfig {
    /** 入口域名：txxkl7s60j.com 同时提供 txapi；启动先走它拿 system/info 里的最新 domains */
    const val BOOT_HOST = "txxkl7s60j.com"

    /** 站点域名（线路），失败自动轮换；旧的 7 条留作最后兜底 */
    val apiHosts: List<String> = listOf(
        BOOT_HOST,
        "5cvr3h.x91qr0.com",
        "bm95qw.ulogbml.com",
        "7eza4j.ucdo215.com",
        "nd8x5a.snfh6q2a.com",
        "r2sku9.u04pjge.com",
        "36vfyc.renzlt8l.com",
        "api.0yhxyky2v099lb9.com",
        "w5r.ogrj4sml9o.com",
        "voi.w9xntvyv4y.com",
        "vtd.mjjvv8hckz.com",
        "2uo.37qq1vajex.com",
        "jnd.hkcch70le4.com",
        "k0f.55txli9922.com",
    )
    const val SIGN_HOST = "api.0yhxyky2v099lb9.com"
    const val SIGN_SALT = "2DCiXDoNmuQrJjxktdLPy5cXcVhoC5pw"
    const val SESSION_ID = "2bd557a935cc4f889d4a13c689d5051f"
    const val DEVICE_ID = "4310ced81499c24b"
    const val API_KEY = "45f6af497734161d"
    const val DART_UA = "Dart/3.12 (dart:io)"
    const val APP_VERSION = "4.79.0"
    const val FINGERPRINT = "45f96859303705101251d93fe9d3adc59bf7d6d768be80860e8695cc40cbb983"

    /** 内置 token（box splash 取到的 txvlog token），打开即可用 */
    const val BAKED_TOKEN = "U_c39087751e799e67077ebd11f17040af_87185097"

    /** splash 取 token 的线路 */
    val splashHosts: List<String> = listOf(
        "http://38.46.10.6:6868/",
        "http://122.10.20.249:6868/",
        "http://168.76.70.26:6868/",
        "http://198.44.248.101:6868/",
        "http://202.95.22.200:6868/",
    )
    const val SPLASH_SALT = "1f2b2cd0f9503f960c2ad3f0194b4175"
    const val SPLASH_AES_KEY = "8992d27bceae2962"
    const val SPLASH_AES_IV = "62233532ac9029c6"

    /** 把设置里选的站点域名 / 上次 system/info 下发的最新域名放到轮换顺序最前面（其余线路仍作为备用） */
    fun hostsWithPrimary(primary: String?, extra: List<String> = emptyList()): List<String> {
        val p = primary?.trim()?.lowercase()?.removePrefix("https://")?.removePrefix("http://")?.trimEnd('/').orEmpty()
        val base = (extra + apiHosts).map { it.trim().lowercase() }.filter { it.isNotEmpty() }.distinct()
        if (p.isEmpty()) return base
        return listOf(p) + base.filter { it != p }
    }
}

internal fun txNowMillis(): Long = Clock.System.now().toEpochMilliseconds()

@OptIn(ExperimentalEncodingApi::class)
internal fun txBase64Decode(s: String): ByteArray = Base64.decode(s.trim())

internal fun txRandomBytes(n: Int): ByteArray = ByteArray(n) { Random.nextInt(256).toByte() }

internal fun txHex(bytes: ByteArray): String {
    val digits = "0123456789abcdef"
    val sb = StringBuilder(bytes.size * 2)
    for (b in bytes) {
        val v = b.toInt() and 0xff
        sb.append(digits[v shr 4])
        sb.append(digits[v and 0x0f])
    }
    return sb.toString()
}

internal fun txHexToBytes(hex: String): ByteArray {
    val out = ByteArray(hex.length / 2)
    for (i in out.indices) {
        out[i] = hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
    }
    return out
}

internal fun txUuid(): String {
    val b = txRandomBytes(16)
    b[6] = ((b[6].toInt() and 0x0f) or 0x40).toByte()
    b[8] = ((b[8].toInt() and 0x3f) or 0x80).toByte()
    val h = txHex(b)
    return h.substring(0, 8) + "-" + h.substring(8, 12) + "-" + h.substring(12, 16) + "-" +
        h.substring(16, 20) + "-" + h.substring(20)
}

/**
 * 糖心 token 管理：内置一个 token，失效（接口 2002 未登录）时自动从 box splash 重新获取。
 */
internal class TangxinSession(
    private val client: HttpClient,
    private val storage: PreferencesStorage? = null,
) {
    private val mutex = Mutex()
    // 优先用上次刷新后持久化的 token；没有或为空时回退到内置 token
    private var current: String = storage?.getString(TOKEN_KEY, "").orEmpty().takeIf { it.isNotBlank() }
        ?: TangxinConfig.BAKED_TOKEN

    val token: String get() = current

    suspend fun refresh(): String? = mutex.withLock {
        // 所有 splash 线路并发请求，谁先返回有效 token 用谁；单个 IP 慢/不通不再拖住加载
        val winner = coroutineScope {
            val results = Channel<String>(Channel.UNLIMITED)
            val jobs = TangxinConfig.splashHosts.map { base ->
                launch {
                    try {
                        val fresh = fetchFromSplash(base)
                        if (fresh.isNotEmpty()) results.trySend(fresh)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Throwable) {
                    }
                }
            }
            val first = withTimeoutOrNull(8000) { results.receive() }
            jobs.forEach { it.cancel() }
            results.close()
            first
        }
        if (winner != null) {
            current = winner
            // 覆盖持久化保存，下次冷启动直接用新 token，不必再用旧内置 token 撞 2002
            storage?.putString(TOKEN_KEY, winner)
        }
        winner
    }

    private suspend fun fetchFromSplash(base: String): String {
        val time = txNowMillis()
        val uuid = txMd5Hex("/box/api/splash" + time + TangxinConfig.SPLASH_SALT)
        val resp = client.get(base + "box/api/splash") {
            timeout {
                requestTimeoutMillis = 6_000
                connectTimeoutMillis = 4_000
                socketTimeoutMillis = 6_000
            }
            header("time", time.toString())
            header("uuid", uuid)
            header("token", "")
            header(HttpHeaders.UserAgent, "okhttp/4.9.3")
        }
        if (!resp.status.isSuccess()) {
            throw DomainException(DomainError.Network("splash HTTP " + resp.status.value, resp.status.value))
        }
        var text = resp.bodyAsText().trim()
        try {
            val el = Json.parseToJsonElement(text)
            text = when (el) {
                is JsonPrimitive -> el.content
                is JsonObject -> (el["data"] as? JsonPrimitive)?.content ?: text
                else -> text
            }
        } catch (_: Throwable) {
        }
        val cipher = txBase64Decode(text)
        val plain = txAesCbcDecrypt(
            TangxinConfig.SPLASH_AES_KEY.encodeToByteArray(),
            TangxinConfig.SPLASH_AES_IV.encodeToByteArray(),
            cipher,
        )
        val json = Json.parseToJsonElement(txGunzip(plain).decodeToString())
        val list = (json as? JsonObject)?.get("data")?.let { (it as? JsonObject)?.get("token") } as? JsonArray
            ?: return ""
        for (el in list) {
            val o = el as? JsonObject ?: continue
            val name = (o["name"] as? JsonPrimitive)?.content ?: continue
            val tok = (o["token"] as? JsonPrimitive)?.content ?: continue
            if (name.contains("txvlog") && tok.isNotBlank()) return tok.trim()
        }
        return ""
    }

    fun savedDomains(): List<String> =
        storage?.getString(DOMAINS_KEY, "").orEmpty()
            .split(",").map { it.trim() }.filter { it.isNotEmpty() }

    fun saveDomains(domains: List<String>) {
        if (domains.isNotEmpty()) storage?.putString(DOMAINS_KEY, domains.joinToString(","))
    }

    private companion object {
        const val TOKEN_KEY = "tangxin_txvlog_token"
        const val DOMAINS_KEY = "tangxin_domains"
    }
}

/**
 * 糖心 App 接口客户端（txapi）：
 *  请求体 = IV(16) + AES-256-CBC-PKCS7(gzip(JSON {token, deviceId, data}))
 *  key = HMAC-SHA256("45f6af497734161d", hex(requestId))
 *  sign = md5(SALT|sessionId|requestId|time|host/txapi/path) + "_" + time
 */
internal class TangxinApi(
    private val session: TangxinSession,
    private val client: HttpClient,
    initialHosts: List<String> = TangxinConfig.apiHosts,
) {
    private var hosts: List<String> = initialHosts
    private var lastSuccessHost: String? = null

    /** 当前优先使用的线路域名：最近一次请求成功的域名（相对播放地址也拼到它上面，避免拼到不可用线路） */
    val primaryHost: String get() = lastSuccessHost ?: hosts.first()

    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    suspend fun post(path: String, data: JsonElement?): JsonObject {
        var refreshed = false
        while (true) {
            val result = postOnce(path, data)
            val status = result["status"]?.let { (it as? JsonPrimitive)?.content } ?: ""
            if (status == "y") {
                if (path == "system/info") applyDynamicDomains(result)
                return result
            }
            val code = (result["errorCode"] as? JsonPrimitive)?.intOrNull
                ?: (result["errorCode"] as? JsonPrimitive)?.content?.toIntOrNull()
                ?: 0
            val message = (result["error"] as? JsonPrimitive)?.content
                ?: (result["msg"] as? JsonPrimitive)?.content
                ?: (result["message"] as? JsonPrimitive)?.content
                ?: "接口错误"
            if (code == 2002 && !refreshed) {
                refreshed = true
                val fresh = session.refresh()
                if (fresh != null) continue
            }
            if (code == 2002) throw DomainException(DomainError.Auth(message))
            throw DomainException(DomainError.Unknown(message))
        }
    }

    /** system/info 会下发当前可用的 domains：更新轮换顺序并持久化，避免写死的线路过期后连不上 */
    private fun applyDynamicDomains(info: JsonObject) {
        val data = info["data"] as? JsonObject ?: return
        val arr = data["domains"] as? JsonArray ?: return
        val list = arr.mapNotNull { el ->
            val raw = (el as? JsonPrimitive)?.content?.trim().orEmpty()
            if (raw.isEmpty()) null
            else raw.removePrefix("https://").removePrefix("http://").trimEnd('/').lowercase()
        }.filter { it.isNotEmpty() }
        if (list.isEmpty()) return
        hosts = (listOfNotNull(lastSuccessHost) + list + hosts).distinct()
        session.saveDomains(list)
    }

    private suspend fun postOnce(path: String, data: JsonElement?): JsonObject {
        val bodyJson = buildJsonObject {
            put("token", JsonPrimitive(session.token))
            put("deviceId", JsonPrimitive(TangxinConfig.DEVICE_ID))
            put("data", data ?: JsonNull)
        }.toString()
        val gz = txGzip(bodyJson.encodeToByteArray())
        val requestId = txUuid()
        val time = txNowMillis()
        val key = txHmacSha256(
            TangxinConfig.API_KEY.encodeToByteArray(),
            txHexToBytes(requestId.replace("-", "")),
        )
        val iv = txRandomBytes(16)
        val cipher = txAesCbcEncrypt(key, iv, gz)
        val body = iv + cipher

        var lastError: Throwable? = null
        for (host in hosts) {
            val url = "https://" + host + "/txapi/" + path
            // 签名里的 uri 用本次实际请求的域名（与原糖心 App / 播放器一致）
            val sign = txMd5Hex(
                TangxinConfig.SIGN_SALT + "|" + TangxinConfig.SESSION_ID + "|" + requestId + "|" + time + "|" +
                    host + "/txapi/" + path
            ) + "_" + time
            try {
                val resp = client.post(url) {
                    header("time", time.toString())
                    header("uuid", requestId)
                    header("systemname", "Android")
                    header("devicebrand", "nubia")
                    header("systemversion", "9")
                    header("devicefingerprint", TangxinConfig.FINGERPRINT)
                    header("devicetype", "android")
                    header("version", TangxinConfig.APP_VERSION)
                    header("fpversion", "3.0.0")
                    header("sdkversion", "1.4.8")
                    header("devicemodel", "NX729J")
                    header("requestid", requestId)
                    header("sessionid", TangxinConfig.SESSION_ID)
                    header("sign", sign)
                    header(HttpHeaders.ContentType, "application/json; charset=utf-8")
                    header(HttpHeaders.UserAgent, TangxinConfig.DART_UA)
                    setBody(body)
                }
                val code = resp.status.value
                if (code == 404 || code == 502 || code == 503) {
                    lastError = DomainException(DomainError.Network("线路 HTTP " + code, code))
                    continue
                }
                if (!resp.status.isSuccess()) {
                    lastError = DomainException(DomainError.Network("HTTP " + code, code))
                    continue
                }
                val raw = resp.body<ByteArray>()
                val parsed = decryptResponse(raw, key)
                lastSuccessHost = host
                return parsed
            } catch (e: CancellationException) {
                throw e
            } catch (e: DomainException) {
                throw e
            } catch (e: Throwable) {
                lastError = e
            }
        }
        throw (lastError as? DomainException)
            ?: DomainException(DomainError.Network("无法连接糖心接口：" + (lastError?.message ?: "未知错误")))
    }

    private fun decryptResponse(raw: ByteArray, key: ByteArray): JsonObject {
        if (raw.size <= 16) throw DomainException(DomainError.Parse("响应过短"))
        val iv = raw.copyOfRange(0, 16)
        val ct = raw.copyOfRange(16, raw.size)
        val plain = try {
            txGunzip(txAesCbcDecrypt(key, iv, ct))
        } catch (e: Throwable) {
            throw DomainException(DomainError.Parse("响应解密失败：" + (e.message ?: "")))
        }
        val text = plain.decodeToString()
        return try {
            json.parseToJsonElement(text).jsonObject
        } catch (e: Throwable) {
            throw DomainException(DomainError.Parse("响应解析失败"))
        }
    }
}

/** 创建糖心后端统一使用的 Ktor 客户端 + 会话 + 接口 */
internal class TangxinBackend(
    primaryHost: String? = null,
    storage: PreferencesStorage? = null,
) {
    val client: HttpClient = HttpClient {
        install(HttpTimeout) {
            requestTimeoutMillis = 25_000
            connectTimeoutMillis = 10_000
            socketTimeoutMillis = 25_000
        }
    }
    val session = TangxinSession(client, storage)
    val api = TangxinApi(
        session,
        client,
        TangxinConfig.hostsWithPrimary(primaryHost, session.savedDomains()),
    )
}
