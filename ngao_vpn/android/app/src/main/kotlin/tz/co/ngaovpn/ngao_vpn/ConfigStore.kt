package tz.co.ngaovpn.ngao_vpn

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The last tunnel configuration and what it is for, so that always-on VPN can
 * start it after a restart without the app. The configuration holds the
 * WireGuard private key, so it is encrypted with an AES key that lives in the
 * Android Keystore and never leaves it. Backups are off for the whole app.
 */
class ConfigStore(context: Context) {
    data class Saved(val config: String, val serverId: String?, val label: String, val lang: String)

    private val file = File(context.noBackupFilesDir, "tunnel.bin")

    private fun key(): SecretKey {
        val store = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        generator.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return generator.generateKey()
    }

    @Synchronized
    fun save(saved: Saved) {
        val plain = JSONObject()
            .put("config", saved.config)
            .put("server_id", saved.serverId ?: JSONObject.NULL)
            .put("label", saved.label)
            .put("lang", saved.lang)
            .toString()
            .toByteArray(Charsets.UTF_8)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val sealed = cipher.iv + cipher.doFinal(plain)
        plain.fill(0)
        val temp = File(file.parentFile, "tunnel.bin.new")
        temp.writeText(Base64.encodeToString(sealed, Base64.NO_WRAP))
        temp.renameTo(file)
    }

    /** Null when nothing is saved, or when it can't be read any more. */
    @Synchronized
    fun load(): Saved? {
        if (!file.exists()) return null
        return try {
            val sealed = Base64.decode(file.readText(), Base64.NO_WRAP)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, sealed, 0, IV_BYTES))
            val j = JSONObject(String(cipher.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES), Charsets.UTF_8))
            Saved(
                j.getString("config"),
                if (j.isNull("server_id")) null else j.getString("server_id"),
                j.optString("label"),
                j.optString("lang", "en"),
            )
        } catch (e: Exception) {
            // A changed key or a damaged file: start again rather than crash.
            file.delete()
            null
        }
    }

    @Synchronized
    fun clear() {
        file.delete()
    }

    private companion object {
        const val KEYSTORE = "AndroidKeyStore"
        const val ALIAS = "ngao_tunnel_config"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_BYTES = 12
    }
}
