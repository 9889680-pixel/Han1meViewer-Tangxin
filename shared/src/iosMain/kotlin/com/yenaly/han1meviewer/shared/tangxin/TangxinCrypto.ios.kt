@file:OptIn(ExperimentalForeignApi::class)

package com.yenaly.han1meviewer.shared.tangxin

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.alloc
import kotlinx.cinterop.convert
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.ptr
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.sizeOf
import kotlinx.cinterop.usePinned
import kotlinx.cinterop.value
import platform.CoreCrypto.CCCrypt
import platform.CoreCrypto.CCHmac
import platform.CoreCrypto.CC_MD5
import platform.CoreCrypto.CC_MD5_DIGEST_LENGTH
import platform.CoreCrypto.kCCAlgorithmAES
import platform.CoreCrypto.kCCDecrypt
import platform.CoreCrypto.kCCEncrypt
import platform.CoreCrypto.kCCOptionPKCS7Padding
import platform.CoreCrypto.kCCSuccess
import platform.CoreCrypto.kCCHmacAlgSHA256
import platform.posix.size_tVar
import platform.zlib.ZLIB_VERSION
import platform.zlib.Z_BUF_ERROR
import platform.zlib.Z_DEFAULT_COMPRESSION
import platform.zlib.Z_DEFAULT_STRATEGY
import platform.zlib.Z_DEFLATED
import platform.zlib.Z_FINISH
import platform.zlib.Z_OK
import platform.zlib.Z_STREAM_END
import platform.zlib.deflate
import platform.zlib.deflateEnd
import platform.zlib.deflateInit2_
import platform.zlib.inflate
import platform.zlib.inflateEnd
import platform.zlib.inflateInit2_
import platform.zlib.z_stream

internal actual fun txMd5Hex(text: String): String {
    val bytes = text.encodeToByteArray()
    val digest = ByteArray(CC_MD5_DIGEST_LENGTH)
    val src = if (bytes.isEmpty()) ByteArray(1) else bytes
    src.usePinned { pinnedBytes ->
        digest.usePinned { pinnedDigest ->
            CC_MD5(
                data = if (bytes.isEmpty()) null else pinnedBytes.addressOf(0),
                len = bytes.size.toUInt(),
                md = pinnedDigest.addressOf(0).reinterpret(),
            )
        }
    }
    return txHex(digest)
}

internal actual fun txHmacSha256(key: ByteArray, message: ByteArray): ByteArray {
    val result = ByteArray(32)
    val keyBytes = if (key.isEmpty()) ByteArray(1) else key
    val msgBytes = if (message.isEmpty()) ByteArray(1) else message
    keyBytes.usePinned { pinnedKey ->
        msgBytes.usePinned { pinnedData ->
            result.usePinned { pinnedResult ->
                CCHmac(
                    algorithm = kCCHmacAlgSHA256,
                    key = if (key.isEmpty()) null else pinnedKey.addressOf(0),
                    keyLength = key.size.toULong(),
                    data = if (message.isEmpty()) null else pinnedData.addressOf(0),
                    dataLength = message.size.toULong(),
                    macOut = pinnedResult.addressOf(0),
                )
            }
        }
    }
    return result
}

private fun txCCCrypt(encrypt: Boolean, key: ByteArray, iv: ByteArray, input: ByteArray): ByteArray {
    val out = ByteArray(input.size + 16)
    return memScoped {
        val moved = alloc<size_tVar>()
        val status = key.usePinned { k ->
            iv.usePinned { i ->
                input.usePinned { d ->
                    out.usePinned { o ->
                        CCCrypt(
                            (if (encrypt) kCCEncrypt else kCCDecrypt).convert(),
                            kCCAlgorithmAES.convert(),
                            kCCOptionPKCS7Padding.convert(),
                            k.addressOf(0),
                            key.size.convert(),
                            i.addressOf(0),
                            if (input.isEmpty()) null else d.addressOf(0),
                            input.size.convert(),
                            o.addressOf(0),
                            out.size.convert(),
                            moved.ptr,
                        )
                    }
                }
            }
        }
        require(status == kCCSuccess) { "AES failed ($status)" }
        out.copyOf(moved.value.toInt())
    }
}

internal actual fun txAesCbcEncrypt(key: ByteArray, iv: ByteArray, plain: ByteArray): ByteArray =
    txCCCrypt(true, key, iv, plain)

internal actual fun txAesCbcDecrypt(key: ByteArray, iv: ByteArray, cipher: ByteArray): ByteArray =
    txCCCrypt(false, key, iv, cipher)

internal actual fun txGzip(data: ByteArray): ByteArray = memScoped {
    val stream = alloc<z_stream>()
    stream.zalloc = null
    stream.zfree = null
    stream.opaque = null
    stream.avail_in = 0u
    stream.next_in = null
    val started = deflateInit2_(
        stream.ptr,
        Z_DEFAULT_COMPRESSION,
        Z_DEFLATED,
        15 + 16,
        8,
        Z_DEFAULT_STRATEGY,
        ZLIB_VERSION,
        sizeOf<z_stream>().toInt(),
    )
    if (started != Z_OK) throw IllegalStateException("deflateInit2 failed: $started")
    try {
        val outCap = data.size + 64 + 32
        val out = ByteArray(outCap)
        val src = if (data.isEmpty()) ByteArray(1) else data
        val produced = src.usePinned { pin ->
            out.usePinned { pout ->
                stream.next_in = pin.addressOf(0).reinterpret()
                stream.avail_in = data.size.toUInt()
                stream.next_out = pout.addressOf(0).reinterpret()
                stream.avail_out = outCap.toUInt()
                val rc = deflate(stream.ptr, Z_FINISH)
                if (rc != Z_STREAM_END) throw IllegalStateException("deflate failed: $rc")
                outCap - stream.avail_out.toInt()
            }
        }
        out.copyOf(produced)
    } finally {
        deflateEnd(stream.ptr)
    }
}

internal actual fun txGunzip(data: ByteArray): ByteArray {
    var cap = maxOf(64 * 1024, data.size * 8)
    while (cap <= 64 * 1024 * 1024) {
        val r = txInflateOnce(data, cap)
        if (r != null) return r
        cap *= 2
    }
    throw IllegalStateException("gunzip failed: output too large")
}

private fun txInflateOnce(data: ByteArray, cap: Int): ByteArray? = memScoped {
    val stream = alloc<z_stream>()
    stream.zalloc = null
    stream.zfree = null
    stream.opaque = null
    stream.avail_in = 0u
    stream.next_in = null
    val initResult = inflateInit2_(
        strm = stream.ptr,
        windowBits = 15 + 16,
        version = ZLIB_VERSION,
        stream_size = sizeOf<z_stream>().toInt(),
    )
    if (initResult != Z_OK) throw IllegalStateException("inflateInit2 failed: $initResult")
    try {
        val out = ByteArray(cap)
        val src = if (data.isEmpty()) ByteArray(1) else data
        val rc = src.usePinned { pin ->
            out.usePinned { pout ->
                stream.next_in = pin.addressOf(0).reinterpret()
                stream.avail_in = data.size.toUInt()
                stream.next_out = pout.addressOf(0).reinterpret()
                stream.avail_out = cap.toUInt()
                inflate(stream.ptr, Z_FINISH)
            }
        }
        when (rc) {
            Z_STREAM_END -> out.copyOf(cap - stream.avail_out.toInt())
            Z_OK, Z_BUF_ERROR -> null
            else -> throw IllegalStateException("inflate failed: $rc")
        }
    } finally {
        inflateEnd(stream.ptr)
    }
}
