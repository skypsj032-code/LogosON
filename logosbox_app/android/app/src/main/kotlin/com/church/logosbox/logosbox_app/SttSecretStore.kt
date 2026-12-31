package com.church.logosbox.logosbox_app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * 5.26.189: Device-only encrypted storage for user-entered STT API keys.
 * Uses Android KeyStore AES-256-GCM + private SharedPreferences.
 * Never logs, prints, or exports keys.
 */
internal object SttSecretStore {
    private const val PREFS_NAME = "logoson_stt_secrets"
    private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
    private const val KEY_ALIAS = "logoson_stt_master_key_v1"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val GCM_IV_LENGTH = 12
    private const val GCM_TAG_BITS = 128
    private val PROVIDER_ID_REGEX = Regex("^[a-z0-9_-]{1,40}$")

    private fun isValidProvider(providerId: String): Boolean =
        PROVIDER_ID_REGEX.matches(providerId)

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun getOrCreateKey(): SecretKey {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        val existing = ks.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        gen.init(spec)
        return gen.generateKey()
    }

    private fun encrypt(plain: String): String {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        val encrypted = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + encrypted.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(encrypted, 0, combined, iv.size, encrypted.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decrypt(encoded: String): String? = runCatching {
        val combined = Base64.decode(encoded, Base64.NO_WRAP)
        if (combined.size <= GCM_IV_LENGTH) return null
        val iv = combined.copyOfRange(0, GCM_IV_LENGTH)
        val ciphertext = combined.copyOfRange(GCM_IV_LENGTH, combined.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
        String(cipher.doFinal(ciphertext), Charsets.UTF_8)
    }.getOrNull()

    fun maskSecret(secret: String): String {
        val trimmed = secret.trim()
        if (trimmed.isEmpty()) return ""
        if (trimmed.length <= 6) return "••••"
        val tail = trimmed.takeLast(4)
        val dashIdx = trimmed.indexOf('-')
        if (dashIdx in 1..4 && trimmed.length >= 10) {
            return trimmed.substring(0, dashIdx + 1) + "••••" + tail
        }
        return "••••$tail"
    }

    fun saveKey(context: Context, providerId: String, secret: String): Boolean {
        if (!isValidProvider(providerId)) return false
        val trimmed = secret.trim()
        if (trimmed.isEmpty() || trimmed.length > 4096) return false
        return runCatching {
            val encoded = encrypt(trimmed)
            prefs(context).edit().putString("k_$providerId", encoded).commit()
        }.getOrDefault(false)
    }

    fun getKey(context: Context, providerId: String): String? {
        if (!isValidProvider(providerId)) return null
        val encoded = prefs(context).getString("k_$providerId", null) ?: return null
        val plain = decrypt(encoded)?.trim()
        return if (plain.isNullOrEmpty()) null else plain
    }

    fun hasKey(context: Context, providerId: String): Boolean =
        getKey(context, providerId) != null

    fun maskedKey(context: Context, providerId: String): String {
        val plain = getKey(context, providerId) ?: return ""
        return maskSecret(plain)
    }

    // Live relay password: same encrypted, backup-excluded store; preserve exact input.
    private const val LIVE_RELAY_KEY = "live_relay_password"

    fun saveLiveRelayPassword(context: Context, password: String): Boolean {
        if (password.isEmpty() || password.length > 4096) return false
        return runCatching {
            val ok = prefs(context).edit().putString(LIVE_RELAY_KEY, encrypt(password)).commit()
            if (ok) com.church.recordmod.AppLog.hideSecret(password)
            ok
        }.getOrDefault(false)
    }

    fun getLiveRelayPassword(context: Context): String? = runCatching {
        val encoded = prefs(context).getString(LIVE_RELAY_KEY, null) ?: return@runCatching null
        val plain = decrypt(encoded)
        if (plain.isNullOrEmpty()) return@runCatching null
        com.church.recordmod.AppLog.hideSecret(plain)
        plain
    }.getOrNull()

    fun deleteLiveRelayPassword(context: Context): Boolean =
        prefs(context).edit().remove(LIVE_RELAY_KEY).commit()

    fun hasLiveRelayPassword(context: Context): Boolean =
        runCatching { prefs(context).contains(LIVE_RELAY_KEY) }.getOrDefault(false)

    fun deleteKey(context: Context, providerId: String): Boolean {
        if (!isValidProvider(providerId)) return false
        return prefs(context).edit().remove("k_$providerId").commit()
    }

    fun statusMap(context: Context, providerIds: List<String>): Map<String, Map<String, Any>> {
        val result = LinkedHashMap<String, Map<String, Any>>()
        for (id in providerIds) {
            if (!isValidProvider(id)) continue
            val plain = getKey(context, id)
            result[id] = mapOf(
                "hasKey" to (plain != null),
                "masked" to if (plain != null) maskSecret(plain) else "",
            )
        }
        return result
    }
}
