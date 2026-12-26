package com.yenaly.han1meviewer.shared.tangxin

/** MD5 hex（小写） */
internal expect fun txMd5Hex(text: String): String

/** HMAC-SHA256 */
internal expect fun txHmacSha256(key: ByteArray, message: ByteArray): ByteArray

/** AES-CBC + PKCS7 填充 */
internal expect fun txAesCbcEncrypt(key: ByteArray, iv: ByteArray, plain: ByteArray): ByteArray

/** AES-CBC 解密并去掉 PKCS7 填充 */
internal expect fun txAesCbcDecrypt(key: ByteArray, iv: ByteArray, cipher: ByteArray): ByteArray

/** gzip 压缩 / 解压 */
internal expect fun txGzip(data: ByteArray): ByteArray

internal expect fun txGunzip(data: ByteArray): ByteArray
