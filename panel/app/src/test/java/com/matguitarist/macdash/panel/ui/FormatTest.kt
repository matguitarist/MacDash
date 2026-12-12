package com.matguitarist.macdash.panel.ui

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Test

class FormatTest {
    private val en = Locale.US
    private val fr = Locale.FRANCE
    private val nbsp = Char(0xA0).toString()

    @Test
    fun tokenCounts() {
        assertEquals("940", Format.count(940, en))
        assertEquals("1.5k", Format.count(1_500, en))
        assertEquals("668k", Format.count(667_592, en))
        assertEquals("92.9M", Format.count(92_854_191, en))
        assertEquals("1.2B", Format.count(1_200_000_000, en))
    }

    @Test
    fun tokenCountsInFrench() {
        assertEquals("668${nbsp}k", Format.count(667_592, fr))
        assertEquals("92,9${nbsp}M", Format.count(92_854_191, fr))
        assertEquals("1,2${nbsp}Md", Format.count(1_200_000_000, fr))
    }

    @Test
    fun backupAge() {
        val now = 1_800_000_000_000L
        fun age(ms: Long) = Format.age(now, now - ms)
        val minute = 60_000L
        val hour = 60 * minute
        assertEquals(Format.Age(Format.AgeUnit.NOW, 0), age(59_000))
        assertEquals(Format.Age(Format.AgeUnit.NOW, 0), Format.age(now, now + minute))
        assertEquals(Format.Age(Format.AgeUnit.MINUTES, 1), age(minute))
        assertEquals(Format.Age(Format.AgeUnit.MINUTES, 59), age(59 * minute + 30_000))
        assertEquals(Format.Age(Format.AgeUnit.HOURS, 1), age(hour))
        assertEquals(Format.Age(Format.AgeUnit.HOURS, 47), age(47 * hour + 59 * minute))
        assertEquals(Format.Age(Format.AgeUnit.DAYS, 2), age(48 * hour))
        assertEquals(Format.Age(Format.AgeUnit.DAYS, 10), age(240 * hour))
    }

    @Test
    fun modelNames() {
        assertEquals("Opus 5.5", Format.modelName("claude-opus-5-5"))
        assertEquals("Haiku 5.5", Format.modelName("claude-haiku-5-5"))
        // A dated snapshot keeps only the major version.
        assertEquals("Sonnet 4", Format.modelName("claude-sonnet-4-20250514"))
        assertEquals("Gemini 4 Neon", Format.modelName("gemini-4-neon-medium"))
        assertEquals("Gemini 3.8 Flash", Format.modelName("gemini-3.8-flash-medium"))
        assertEquals("Gemini 2.5 Pro", Format.modelName("gemini-2.5-pro"))
        assertEquals("gpt-x", Format.modelName("gpt-x"))
    }

    @Test
    fun wattsTemperaturesAndPercents() {
        assertEquals("32 W", Format.watts(31.6, en))
        assertEquals("0.4 W", Format.watts(0.36, en))
        assertEquals("0,4 W", Format.watts(0.36, fr))
        // A no-break space keeps the unit with its number.
        assertEquals("54${nbsp}°C", Format.celsius(54.4, en))
        assertEquals("8%", Format.percent(8.7, en))
        assertEquals("8${nbsp}%", Format.percent(8.7, fr))
    }

    @Test
    fun networkInBitsAndSizesInThousands() {
        assertEquals("8.0 Kbps", Format.bitsPerSecond(1_000, en))
        assertEquals("0 bps", Format.bitsPerSecond(0, en))
        assertEquals("17.2 GB", Format.bytes(17_179_869_184, en))
        assertEquals("66.0 GB", Format.bytes(66_000_000_000, en))
    }

    @Test
    fun networkAndSizesInFrench() {
        assertEquals("8,0 kbit/s", Format.bitsPerSecond(1_000, fr))
        assertEquals("17,2 Go", Format.bytes(17_179_869_184, fr))
        assertEquals("789 Go", Format.bytes(789_000_000_000, fr))
    }
}
