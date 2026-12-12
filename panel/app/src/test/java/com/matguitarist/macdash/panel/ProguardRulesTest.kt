package com.matguitarist.macdash.panel

import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ProguardRulesTest {
    @Test
    fun keepsComponentRegistrarConstructorsForR8FullMode() {
        val rules = File("proguard-rules.pro").readText()
        val hasRule = Regex(
            """-keep\s+class\s+\*\s+implements\s+com\.google\.firebase\.components\.ComponentRegistrar\s*\{[^}]*<init>\s*\(\s*\)\s*;[^}]*\}""",
            RegexOption.DOT_MATCHES_ALL,
        ).containsMatchIn(rules)
        assertTrue(
            "proguard-rules.pro must keep no-arg <init>() on ComponentRegistrar implementations for ML Kit / GmsBarcodeScanning under R8 full mode",
            hasRule,
        )
    }
}
