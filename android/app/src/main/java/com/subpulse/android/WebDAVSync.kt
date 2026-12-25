package com.subpulse.android

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Credentials
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.security.SecureRandom
import java.util.Base64
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

data class WebDAVConfig(
    val enabled: Boolean = false,
    val serverUrl: String = "",
    val username: String = "",
    val password: String = "",
    val remotePath: String = "SubPulse/sync.json",
    val encryptionPassphrase: String = "",
    val autoSync: Boolean = true
) {
    val isConfigured: Boolean
        get() {
            val base = serverUrl.trim()
            return enabled && (base.startsWith("http://") || base.startsWith("https://"))
        }
}

/** 跨端互通的 AES-256-GCM + PBKDF2-HMAC-SHA256 加解密工具（与 macOS / iOS SubPulseCore 100% 互通） */
object SyncCrypto {
    const val DEFAULT_ITERATIONS = 100_000

    fun encrypt(plaintext: ByteArray, passphrase: String): ByteArray {
        val random = SecureRandom()
        val salt = ByteArray(16).also { random.nextBytes(it) }
        val nonce = ByteArray(12).also { random.nextBytes(it) }
        val key = deriveKey(passphrase, salt, DEFAULT_ITERATIONS)

        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(128, nonce))
        val cipherAndTag = cipher.doFinal(plaintext)

        val envelope = JSONObject().apply {
            put("encrypted", true)
            put("algorithm", "AES-256-GCM-PBKDF2-SHA256")
            put("iterations", DEFAULT_ITERATIONS)
            put("salt", Base64.getEncoder().encodeToString(salt))
            put("nonce", Base64.getEncoder().encodeToString(nonce))
            put("ciphertext", Base64.getEncoder().encodeToString(cipherAndTag))
        }
        return envelope.toString(2).toByteArray(Charsets.UTF_8)
    }

    fun decrypt(data: ByteArray, passphrase: String): ByteArray {
        val text = data.toString(Charsets.UTF_8)
        val obj = try {
            JSONObject(text)
        } catch (_: Exception) {
            return data
        }
        if (!obj.optBoolean("encrypted", false)) {
            return data
        }
        val pass = passphrase.trim()
        if (pass.isEmpty()) {
            throw IllegalStateException("远端配置已加密，请填写解密密码")
        }
        return try {
            val iterations = obj.optInt("iterations", DEFAULT_ITERATIONS).coerceAtLeast(1000)
            val salt = Base64.getDecoder().decode(obj.getString("salt"))
            val nonce = Base64.getDecoder().decode(obj.getString("nonce"))
            val cipherAndTag = Base64.getDecoder().decode(obj.getString("ciphertext"))
            val key = deriveKey(pass, salt, iterations)

            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, nonce))
            cipher.doFinal(cipherAndTag)
        } catch (e: Exception) {
            throw IllegalStateException("解密失败，请检查同步密码是否正确")
        }
    }

    private fun deriveKey(passphrase: String, salt: ByteArray, iterations: Int): SecretKeySpec {
        val spec = PBEKeySpec(passphrase.toCharArray(), salt, iterations, 256)
        val factory = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
        val bytes = factory.generateSecret(spec).encoded
        return SecretKeySpec(bytes, "AES")
    }
}

object WebDAVClient {
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    private fun normalizeBaseUrl(config: WebDAVConfig): String {
        val raw = config.serverUrl.trim()
        if (!raw.startsWith("http://") && !raw.startsWith("https://")) {
            throw IllegalArgumentException("WebDAV 地址未配置或格式无效")
        }
        return if (raw.endsWith("/")) raw else "$raw/"
    }

    private fun buildTargetUrl(config: WebDAVConfig): String {
        val base = normalizeBaseUrl(config)
        val path = config.remotePath.trim().trimStart('/').ifEmpty { "SubPulse/sync.json" }
        return base + path
    }

    private fun buildParentUrl(config: WebDAVConfig): String? {
        val target = buildTargetUrl(config)
        val base = normalizeBaseUrl(config)
        val idx = target.lastIndexOf('/')
        if (idx <= base.length - 1) return null
        return target.substring(0, idx + 1)
    }

    private fun Request.Builder.withAuth(config: WebDAVConfig): Request.Builder {
        header("User-Agent", "SubPulse-WebDAV/1.4")
        val user = config.username.trim()
        val pass = config.password.trim()
        if (user.isNotEmpty() || pass.isNotEmpty()) {
            header("Authorization", Credentials.basic(user, pass, Charsets.UTF_8))
        }
        return this
    }

    suspend fun testConnection(config: WebDAVConfig): Result<Unit> = withContext(Dispatchers.IO) {
        try {
            val base = normalizeBaseUrl(config)
            val req = Request.Builder()
                .url(base)
                .withAuth(config)
                .header("Depth", "0")
                .method("PROPFIND", ByteArray(0).toRequestBody(null))
                .build()
            client.newCall(req).execute().use { resp ->
                if (resp.code in 200..299) {
                    Result.success(Unit)
                } else {
                    Result.failure(IllegalStateException("WebDAV 服务器返回错误（HTTP ${resp.code}）"))
                }
            }
        } catch (e: Exception) {
            Result.failure(IllegalStateException("WebDAV 连接失败：${e.message ?: "未知错误"}"))
        }
    }

    suspend fun uploadJson(jsonText: String, config: WebDAVConfig): Result<Unit> = withContext(Dispatchers.IO) {
        try {
            val targetUrl = buildTargetUrl(config)
            buildParentUrl(config)?.let { parentUrl ->
                runCatching {
                    val mkcol = Request.Builder()
                        .url(parentUrl)
                        .withAuth(config)
                        .method("MKCOL", ByteArray(0).toRequestBody(null))
                        .build()
                    client.newCall(mkcol).execute().close()
                }
            }

            val rawBytes = jsonText.toByteArray(Charsets.UTF_8)
            val pass = config.encryptionPassphrase.trim()
            val payloadBytes = if (pass.isEmpty()) rawBytes else SyncCrypto.encrypt(rawBytes, pass)

            val req = Request.Builder()
                .url(targetUrl)
                .withAuth(config)
                .put(payloadBytes.toRequestBody("application/json; charset=utf-8".toMediaType()))
                .build()

            client.newCall(req).execute().use { resp ->
                if (resp.code in 200..299) {
                    Result.success(Unit)
                } else {
                    Result.failure(IllegalStateException("WebDAV 上传失败（HTTP ${resp.code}）"))
                }
            }
        } catch (e: Exception) {
            Result.failure(IllegalStateException("WebDAV 上传失败：${e.message ?: "未知错误"}"))
        }
    }

    suspend fun downloadJson(config: WebDAVConfig): Result<String?> = withContext(Dispatchers.IO) {
        try {
            val targetUrl = buildTargetUrl(config)
            val req = Request.Builder()
                .url(targetUrl)
                .withAuth(config)
                .get()
                .build()
            client.newCall(req).execute().use { resp ->
                if (resp.code == 404) {
                    return@withContext Result.success(null)
                }
                if (resp.code !in 200..299) {
                    return@withContext Result.failure(IllegalStateException("WebDAV 下载失败（HTTP ${resp.code}）"))
                }
                val bytes = resp.body?.bytes() ?: return@withContext Result.success(null)
                val plainBytes = SyncCrypto.decrypt(bytes, config.encryptionPassphrase)
                Result.success(plainBytes.toString(Charsets.UTF_8))
            }
        } catch (e: Exception) {
            Result.failure(IllegalStateException(e.message ?: "WebDAV 下载失败"))
        }
    }
}
