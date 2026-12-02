package com.matguitarist.macdash.panel.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class FormatTest {
    @Test
    fun tokenCounts() {
        assertEquals("940", Format.count(940))
        assertEquals("1.5k", Format.count(1_500))
        assertEquals("668k", Format.count(667_592))
        assertEquals("92.9M", Format.count(92_854_191))
        assertEquals("1.2B", Format.count(1_200_000_000))
    }

    @Test
    fun modelNames() {
        assertEquals("Opus 5.5", Format.modelName("claude-opus-5-5"))
        assertEquals("Haiku 5.5", Format.modelName("claude-haiku-5-5"))
        // A dated snapshot keeps only the major version.
        assertEquals("Sonnet 4", Format.modelName("claude-sonnet-4-20250514"))
        assertEquals("gpt-x", Format.modelName("gpt-x"))
    }

    @Test
    fun wattsAndTemperatures() {
        assertEquals("32 W", Format.watts(31.6))
        assertEquals("0.4 W", Format.watts(0.36))
        // A no-break space (U+00A0) keeps the unit with its number.
        assertEquals("54 °C", Format.celsius(54.4))
    }

    @Test
    fun networkInBitsAndSizesInThousands() {
        assertEquals("8.0 Kbps", Format.bitsPerSecond(1_000))
        assertEquals("0 bps", Format.bitsPerSecond(0))
        assertEquals("17.2 GB", Format.bytes(17_179_869_184))
        assertEquals("66.0 GB", Format.bytes(66_000_000_000))
    }
}
