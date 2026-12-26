package com.yenaly.han1meviewer.shared.tangxin

import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

class TangxinCryptoJvmTest {
    @Test
    fun md5MatchesKnownVector() {
        assertEquals("900150983cd24fb0d6963f7d28e17f72", txMd5Hex("abc"))
    }

    @Test
    fun hmacMatchesKnownVector() {
        val mac = txHmacSha256(
            "key".encodeToByteArray(),
            "The quick brown fox jumps over the lazy dog".encodeToByteArray(),
        )
        assertEquals("f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8", txHex(mac))
    }

    @Test
    fun gzipRoundtrip() {
        val sample = """{"token":"U_c39087751e799e67077ebd11f17040af_87185097","deviceId":"4310ced81499c24b","data":""}""".encodeToByteArray()
        assertContentEquals(sample, txGunzip(txGzip(sample)))
    }

    @Test
    fun aesRoundtrip() {
        val key = txHmacSha256("45f6af497734161d".encodeToByteArray(), txHexToBytes("00112233445566778899aabbccddeeff"))
        val iv = ByteArray(16) { it.toByte() }
        val plain = "hello 糖心".encodeToByteArray()
        assertContentEquals(plain, txAesCbcDecrypt(key, iv, txAesCbcEncrypt(key, iv, plain)))
    }

    @Test
    fun aesPadsToBlockSize() {
        val key = ByteArray(32) { 1 }
        val iv = ByteArray(16)
        val cipher = txAesCbcEncrypt(key, iv, ByteArray(16))
        assertEquals(32, cipher.size)
    }

    @Test
    fun uuidFormat() {
        assertEquals(36, txUuid().length)
        assertEquals('-', txUuid()[8])
    }

    @Test
    fun signFormat() {
        val sign = txMd5Hex("a|b|c|d|e")
        assertEquals(32, sign.length)
        assertEquals("65", txHex(txHexToBytes("65")))
    }
}
