package com.matguitarist.macdash.panel.ui

import java.util.Locale

/**
 * Human-readable formatting for the dashboard, in the phone's language:
 * "13.4 GB" and "8.0 Kbps" in English, "13,4 Go" and "8,0 kbit/s" in French.
 */
object Format {
    /** No-break space: keeps a unit on the line of its number. */
    private val NBSP = Char(0xA0)

    private fun isFrench(locale: Locale) = locale.language == "fr"

    private fun byteUnits(locale: Locale) =
        if (isFrench(locale)) listOf("o", "Ko", "Mo", "Go", "To") else listOf("B", "KB", "MB", "GB", "TB")

    private fun bitUnits(locale: Locale) =
        if (isFrench(locale)) listOf("bit/s", "kbit/s", "Mbit/s", "Gbit/s") else listOf("bps", "Kbps", "Mbps", "Gbps")

    /** "8%" in English, "8 %" in French. */
    fun percent(value: Double, locale: Locale = Locale.getDefault()): String =
        if (isFrench(locale)) "${value.toInt()}${NBSP}%" else "${value.toInt()}%"

    /** How long ago a backup was: which string to use and the number for it. */
    enum class AgeUnit { NOW, MINUTES, HOURS, DAYS }

    data class Age(val unit: AgeUnit, val value: Long)

    /** < 1 min "just now", < 60 min minutes, < 48 h hours, else days. Times in milliseconds. */
    fun age(nowMillis: Long, thenMillis: Long): Age {
        val minutes = ((nowMillis - thenMillis) / 60_000).coerceAtLeast(0)
        return when {
            minutes < 1 -> Age(AgeUnit.NOW, 0)
            minutes < 60 -> Age(AgeUnit.MINUTES, minutes)
            minutes < 48 * 60 -> Age(AgeUnit.HOURS, minutes / 60)
            else -> Age(AgeUnit.DAYS, minutes / (24 * 60))
        }
    }

    /** 1000-based like Finder and Activity Monitor on macOS. */
    fun bytes(value: Long, locale: Locale = Locale.getDefault()): String =
        scale(value.toDouble(), byteUnits(locale), 1000.0, locale)

    /** Network rates in bits per second, like ISP plans and speed tests. */
    fun bitsPerSecond(bytesPerSecond: Long, locale: Locale = Locale.getDefault()): String =
        scale(bytesPerSecond * 8.0, bitUnits(locale), 1000.0, locale)

    /** "32 W", "3.6 W": one decimal only under 10 W, where it means something. */
    fun watts(value: Double, locale: Locale = Locale.getDefault()): String =
        if (value >= 10) String.format(locale, "%.0f W", value)
        else String.format(locale, "%.1f W", value)

    /** "88.4", "88,4": a figure with no unit, such as macOS's energy impact. */
    fun number(value: Double, locale: Locale = Locale.getDefault()): String = String.format(locale, "%.1f", value)

    /** "54 °C", with a no-break space. */
    fun celsius(value: Double, locale: Locale = Locale.getDefault()): String =
        String.format(locale, "%.0f%s°C", value, NBSP)

    /** Token counts: "940", "667k", "92.9M"; in French "667 k", "92,9 M", "1,2 Md". */
    fun count(value: Long, locale: Locale = Locale.getDefault()): String {
        val french = isFrench(locale)
        val space = if (french) NBSP.toString() else ""
        val billions = if (french) "Md" else "B"
        return when {
            value >= 1_000_000_000 -> String.format(locale, "%.1f%s%s", value / 1e9, space, billions)
            value >= 1_000_000 -> String.format(locale, "%.1f%sM", value / 1e6, space)
            value >= 10_000 -> String.format(locale, "%.0f%sk", value / 1e3, space)
            value >= 1_000 -> String.format(locale, "%.1f%sk", value / 1e3, space)
            else -> value.toString()
        }
    }

    /**
     * "claude-opus-5-5" → "Opus 5.5", "gemini-4-neon-medium" → "Gemini 4 Neon";
     * anything else unchanged. Product names stay as their makers write them.
     */
    fun modelName(model: String): String {
        Regex("""^claude-([a-z]+)-(\d+)(?:-(\d+))?""").find(model)?.let { match ->
            val (family, major, minor) = match.destructured
            val version = if (minor.isEmpty() || minor.length > 2) major else "$major.$minor"
            return family.replaceFirstChar { it.uppercase() } + " " + version
        }
        Regex("""^gemini-(\d+(?:[.-]\d+)?)-([a-z]+)""").find(model)?.let { match ->
            val (rawVersion, variant) = match.destructured
            val version = rawVersion.replace('-', '.')
            return "Gemini $version ${variant.replaceFirstChar { it.uppercase() }}"
        }
        return model
    }

    private fun scale(value: Double, units: List<String>, step: Double, locale: Locale): String {
        var scaled = value
        var unitIndex = 0
        while (scaled >= step && unitIndex < units.lastIndex) {
            scaled /= step
            unitIndex++
        }
        val decimals = if (scaled >= 100 || unitIndex == 0) 0 else 1
        return String.format(locale, "%.${decimals}f %s", scaled, units[unitIndex])
    }
}
