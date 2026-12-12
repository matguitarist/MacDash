package com.matguitarist.macdash.panel.data

import android.content.Context

/** Remembers the last connection so the panel reconnects on its own after a reboot. */
class ConnectionSettings(context: Context) {
    private val prefs = context.getSharedPreferences("connection", Context.MODE_PRIVATE)

    fun load(): ConnectionTarget? {
        val host = prefs.getString(KEY_HOST, null) ?: return null
        return ConnectionTarget(
            host = host,
            port = prefs.getInt(KEY_PORT, DEFAULT_PORT),
            token = prefs.getString(KEY_TOKEN, null),
            certFingerprint = prefs.getString(KEY_CERT_FP, null),
        )
    }

    fun save(target: ConnectionTarget) {
        prefs.edit()
            .putString(KEY_HOST, target.host)
            .putInt(KEY_PORT, target.port)
            .putString(KEY_TOKEN, target.token)
            .putString(KEY_CERT_FP, target.certFingerprint)
            .apply()
    }

    fun loadBackdropId(): String? = prefs.getString(KEY_BACKDROP, null)

    fun saveBackdropId(id: String) {
        prefs.edit().putString(KEY_BACKDROP, id).apply()
    }

    fun clear() {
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
