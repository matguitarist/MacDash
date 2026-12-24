package com.matguitarist.macdash.panel.data

import android.content.SharedPreferences
import io.github.matguitarist.androidlib.store.InMemorySecrets
import io.github.matguitarist.androidlib.store.SecretException
import io.github.matguitarist.androidlib.store.Secrets
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class ConnectionSettingsTest {
    private val prefs = FakePreferences()
    private val secrets = InMemorySecrets()
    private val settings = ConnectionSettings(prefs, secrets)
    private val wifi = ConnectionTarget("192.168.1.20", 8766, "K7QX4M", "ab".repeat(32))

    @Test
    fun thePairingCodeIsNeverSavedInTheClear() {
        settings.save(wifi)
        assertEquals(wifi, settings.load())
        assertFalse(prefs.values.values.any { it == "K7QX4M" })
    }

    @Test
    fun aCodeSavedByAnOlderPanelMovesToTheKeystore() {
        prefs.values.putAll(mapOf("host" to "192.168.1.20", "port" to 8765, "token" to "K7QX4M"))
        assertEquals("K7QX4M", settings.load()?.token)
        assertFalse("token" in prefs.values)
        assertEquals("K7QX4M", settings.load()?.token)
    }

    @Test
    fun aKeystoreThatFailsKeepsTheOldCodeWorking() {
        prefs.values.putAll(mapOf("host" to "192.168.1.20", "port" to 8765, "token" to "K7QX4M"))
        val broken = object : Secrets {
            override fun read(name: String): ByteArray? = null
            override fun write(name: String, value: ByteArray?) = throw SecretException("no")
            override fun contains(name: String) = false
        }
        assertEquals("K7QX4M", ConnectionSettings(prefs, broken).load()?.token)
        assertEquals("K7QX4M", prefs.values["token"])
    }

    @Test
    fun disconnectingForgetsTheCode() {
        settings.save(wifi)
        settings.clear()
        assertNull(settings.load())
        assertFalse("token" in secrets)
    }

    @Test
    fun usbNeedsNoCode() {
        settings.save(wifi)
        settings.save(ConnectionTarget("127.0.0.1", 8765, null))
        assertNull(settings.load()?.token)
    }
}

/** Preferences in memory: the JVM has no Android ones. */
private class FakePreferences : SharedPreferences {
    val values = mutableMapOf<String, Any?>()
    override fun getAll(): MutableMap<String, *> = values
    override fun getString(key: String, default: String?) = values[key] as String? ?: default
    override fun getInt(key: String, default: Int) = values[key] as Int? ?: default
    override fun contains(key: String) = key in values
    override fun getStringSet(key: String, default: MutableSet<String>?) = default
    override fun getLong(key: String, default: Long) = default
    override fun getFloat(key: String, default: Float) = default
    override fun getBoolean(key: String, default: Boolean) = default
    override fun registerOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
    override fun unregisterOnSharedPreferenceChangeListener(l: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
    override fun edit() = object : SharedPreferences.Editor {
        private fun set(key: String, value: Any?) = apply { if (value == null) values.remove(key) else values[key] = value }
        override fun putString(key: String, value: String?) = set(key, value)
        override fun putInt(key: String, value: Int) = set(key, value)
        override fun putStringSet(key: String, value: MutableSet<String>?) = set(key, value)
        override fun putLong(key: String, value: Long) = set(key, value)
        override fun putFloat(key: String, value: Float) = set(key, value)
        override fun putBoolean(key: String, value: Boolean) = set(key, value)
        override fun remove(key: String) = set(key, null)
        override fun clear() = apply { values.clear() }
        override fun commit() = true
        override fun apply() = Unit
    }
}
