package com.matguitarist.macdash.panel.ui

import java.util.Locale

/** Human-readable formatting for the dashboard. */
object Format {
    private val byteUnits = listOf("B", "KB", "MB", "GB", "TB")
    private val bitUnits = listOf("bps", "Kbps", "Mbps", "Gbps")

    fun percent(value: Double): String = "${value.toInt()}%"

    /** 1000-based like Finder and Activity Monitor on macOS. */
    fun bytes(value: Long): String = scale(value.toDouble(), byteUnits, 1000.0)

    /** Network rates in bits per second, like ISP plans and speed tests. */
    fun bitsPerSecond(bytesPerSecond: Long): String =
        scale(bytesPerSecond * 8.0, bitUnits, 1000.0)

    /** "32 W", "3.6 W": one decimal only under 10 W, where it means something. */
    fun watts(value: Double): String =
        if (value >= 10) String.format(Locale.US, "%.0f W", value)
        else String.format(Locale.US, "%.1f W", value)

    /** "54 °C". The space is a no-break space (U+00A0) so the unit never wraps alone. */
    fun celsius(value: Double): String = String.format(Locale.US, "%.0f °C", value)

    private fun scale(value: Double, units: List<String>, step: Double): String {
        var scaled = value
        var unitIndex = 0
        while (scaled >= step && unitIndex < units.lastIndex) {
            scaled /= step
            unitIndex++
        }
        val decimals = if (scaled >= 100 || unitIndex == 0) 0 else 1
        return String.format(Locale.US, "%.${decimals}f %s", scaled, units[unitIndex])
    }
}
