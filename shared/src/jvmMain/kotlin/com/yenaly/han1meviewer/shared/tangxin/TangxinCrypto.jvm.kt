package com.yenaly.han1meviewer.shared.tangxin

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

internal actual fun txMd5Hex(text: String): String {
    val d = MessageDigest.getInstance("MD5").digest(text.toByteArray(Charsets.UTF_8))
    return txHex(d)
}

internal actual fun txHmacSha256(key: ByteArray, message: ByteArray): ByteArray {
    val mac = Mac.getInstance("HmacSHA256")
    mac.init(SecretKeySpec(key, "HmacSHA256"))
    return mac.doFinal(message)
}

internal actual fun txAesCbcEncrypt(key: ByteArray, iv: ByteArray, plain: ByteArray): ByteArray {
    val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
    cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv))
    return cipher.doFinal(plain)
}

internal actual fun txAesCbcDecrypt(key: ByteArray, iv: ByteArray, cipher: ByteArray): ByteArray {
    val c = Cipher.getInstance("AES/CBC/PKCS5Padding")
    c.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv))
    return c.doFinal(cipher)
}

internal actual fun txGzip(data: ByteArray): ByteArray {
    val bos = ByteArrayOutputStream()
    GZIPOutputStream(bos).use { it.write(data) }
    return bos.toByteArray()
}

internal actual fun txGunzip(data: ByteArray): ByteArray {
    val bos = ByteArrayOutputStream()
    GZIPInputStream(ByteArrayInputStream(data)).use { it.copyTo(bos) }
    return bos.toByteArray()
}
