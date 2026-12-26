@file:OptIn(ExperimentalForeignApi::class)

package com.yenaly.han1meviewer.shared.tangxin

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.ULongVar
import kotlinx.cinterop.UByteVar
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.alloc
import kotlinx.cinterop.convert
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.ptr
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.sizeOf
import kotlinx.cinterop.usePinned
import platform.CommonCrypto.CCCrypt
import platform.CommonCrypto.CCHmac
import platform.CommonCrypto.CC_MD5
import platform.CommonCrypto.CC_MD5_DIGEST_LENGTH
import platform.CommonCrypto.kCCAlgorithmAES
import platform.CommonCrypto.kCCBlockSizeAES128
import platform.CommonCrypto.kCCOptionPKCS7Padding
import platform.CommonCrypto.kCCSuccess
import platform.CommonCrypto.kCCHmacAlgSHA256
import platform.posix.memset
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
import platform.zlib.zlibVersion

internal actual fun txMd5Hex(text: String): String {
    val data = text.encodeToByteArray()
    val digest = ByteArray(CC_MD5_DIGEST_LENGTH)
    val src = if (data.isEmpty()) ByteArray(1) else data
    src.usePinned { srcPin ->
        digest.usePinned { dstPin ->
            CC_MD5(srcPin.addressOf(0), data.size.convert(), dstPin.addressOf(0).reinterpret<UByteVar>())
        }
    }
    return txHex(digest)
}

internal actual fun txHmacSha256(key: ByteArray, message: ByteArray): ByteArray {
    val out = ByteArray(32)
    val keyBytes = if (key.isEmpty()) ByteArray(1) else key
    val msgBytes = if (message.isEmpty()) ByteArray(1) else message
    keyBytes.usePinned { kp ->
        msgBytes.usePinned { mp ->
            out.usePinned { op ->
                CCHmac(
                    kCCHmacAlgSHA256,
                    kp.addressOf(0), key.size.convert(),
                    mp.addressOf(0), message.size.convert(),
                    op.addressOf(0),
                )
            }
        }
    }
    return out
}

private fun txCCCrypt(op: Int, key: ByteArray, iv: ByteArray, input: ByteArray): ByteArray {
    val outCap = input.size + kCCBlockSizeAES128 + 16
    val out = ByteArray(outCap)
    val src = if (input.isEmpty()) ByteArray(1) else input
    val moved: Int = memScoped {
        val movedVar = alloc<ULongVar>()
        val status = src.usePinned { pin ->
            key.usePinned { kp ->
                iv.usePinned { ip ->
                    out.usePinned { op2 ->
                        CCCrypt(
                            op.convert(), kCCAlgorithmAES, kCCOptionPKCS7Padding,
                            kp.addressOf(0), key.size.convert(),
                            ip.addressOf(0),
                            pin.addressOf(0), input.size.convert(),
                            op2.addressOf(0), outCap.convert(),
                            movedVar.ptr,
                        )
                    }
                }
            }
        }
        if (status.toInt() != kCCSuccess.toInt()) {
            throw IllegalStateException("CCCrypt failed: $status")
        }
        movedVar.value.toInt()
    }
    return out.copyOf(moved)
}

internal actual fun txAesCbcEncrypt(key: ByteArray, iv: ByteArray, plain: ByteArray): ByteArray =
    txCCCrypt(0, key, iv, plain)

internal actual fun txAesCbcDecrypt(key: ByteArray, iv: ByteArray, cipher: ByteArray): ByteArray =
    txCCCrypt(1, key, iv, cipher)

internal actual fun txGzip(data: ByteArray): ByteArray = memScoped {
    val strm = alloc<z_stream>()
    memset(strm.ptr, 0, sizeOf<z_stream>().convert())
    val initRc = deflateInit2_(
        strm.ptr,
        Z_DEFAULT_COMPRESSION,
        Z_DEFLATED,
        15 + 16,
        8,
        Z_DEFAULT_STRATEGY,
        zlibVersion(),
        sizeOf<z_stream>().convert(),
    )
    if (initRc != Z_OK) throw IllegalStateException("deflateInit2 failed: $initRc")
    try {
        val outCap = data.size + 64 + 32
        val out = ByteArray(outCap)
        val src = if (data.isEmpty()) ByteArray(1) else data
        val produced = src.usePinned { pin ->
            out.usePinned { pout ->
                strm.next_in = pin.addressOf(0).reinterpret<UByteVar>()
                strm.avail_in = data.size.toUInt()
                strm.next_out = pout.addressOf(0).reinterpret<UByteVar>()
                strm.avail_out = outCap.toUInt()
                val rc = deflate(strm.ptr, Z_FINISH)
                if (rc != Z_STREAM_END) throw IllegalStateException("deflate failed: $rc")
                outCap - strm.avail_out.toInt()
            }
        }
        out.copyOf(produced)
    } finally {
        deflateEnd(strm.ptr)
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
    val strm = alloc<z_stream>()
    memset(strm.ptr, 0, sizeOf<z_stream>().convert())
    val initRc = inflateInit2_(strm.ptr, 15 + 16, zlibVersion(), sizeOf<z_stream>().convert())
    if (initRc != Z_OK) throw IllegalStateException("inflateInit2 failed: $initRc")
    try {
        val out = ByteArray(cap)
        val src = if (data.isEmpty()) ByteArray(1) else data
        val rc = src.usePinned { pin ->
            out.usePinned { pout ->
                strm.next_in = pin.addressOf(0).reinterpret<UByteVar>()
                strm.avail_in = data.size.toUInt()
                strm.next_out = pout.addressOf(0).reinterpret<UByteVar>()
                strm.avail_out = cap.toUInt()
                inflate(strm.ptr, Z_FINISH)
            }
        }
        when (rc) {
            Z_STREAM_END -> out.copyOf(cap - strm.avail_out.toInt())
            Z_OK, -5 -> null
            else -> throw IllegalStateException("inflate failed: $rc")
        }
    } finally {
        inflateEnd(strm.ptr)
    }
}
