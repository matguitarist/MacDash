package com.matguitarist.macdash.panel.data

import android.content.Context
import android.content.SharedPreferences
import io.github.matguitarist.androidlib.store.SecretException
import io.github.matguitarist.androidlib.store.SecretStore
import io.github.matguitarist.androidlib.store.Secrets

/**
 * Remembers the last connection so the panel reconnects on its own after a reboot.
 * The pairing code is kept encrypted by the Android Keystore; the rest isn't secret.
 */
class ConnectionSettings(private val prefs: SharedPreferences, private val secrets: Secrets) {

    constructor(context: Context) : this(
        context.getSharedPreferences("connection", Context.MODE_PRIVATE),
        SecretStore(context, "connection_secrets"),
    )

    /** Opens the Keystore: a few milliseconds, so read it once and keep it. */
    fun load(): ConnectionTarget? {
        val host = prefs.getString(KEY_HOST, null) ?: return null
        return ConnectionTarget(
            host = host,
            port = prefs.getInt(KEY_PORT, DEFAULT_PORT),
            token = loadToken(),
            certFingerprint = prefs.getString(KEY_CERT_FP, null),
        )
    }

    /** Panels before 0.8.0 saved the code in the clear: it moves to the Keystore the first time it's read. */
    private fun loadToken(): String? {
        val plain = prefs.getString(KEY_TOKEN, null) ?: return secrets.string(KEY_TOKEN)
        if (saveToken(plain)) prefs.edit().remove(KEY_TOKEN).apply()
        return plain
    }

    private fun saveToken(token: String?): Boolean = try {
        secrets.set(KEY_TOKEN, token)
        true
    } catch (_: SecretException) {
        false
    }

    /** A code the Keystore refuses isn't saved at all: the person types it again next time. */
    fun save(target: ConnectionTarget) {
        saveToken(target.token)
        prefs.edit()
            .putString(KEY_HOST, target.host)
            .putInt(KEY_PORT, target.port)
            .remove(KEY_TOKEN)
            .putString(KEY_CERT_FP, target.certFingerprint)
            .apply()
    }

    fun loadBackdropId(): String? = prefs.getString(KEY_BACKDROP, null)

    fun saveBackdropId(id: String) {
        prefs.edit().putString(KEY_BACKDROP, id).apply()
    }

    fun clear() {
        saveToken(null)
        prefs.edit()
            .remove(KEY_HOST)
            .remove(KEY_PORT)
            .remove(KEY_TOKEN)
            .remove(KEY_CERT_FP)
            .apply()
    }

    companion object {
        const val DEFAULT_PORT = 8765
        private const val KEY_HOST = "host"
        private const val KEY_PORT = "port"
        private const val KEY_TOKEN = "token"
        private const val KEY_CERT_FP = "certFingerprint"
        private const val KEY_BACKDROP = "backdrop"
    }
}
