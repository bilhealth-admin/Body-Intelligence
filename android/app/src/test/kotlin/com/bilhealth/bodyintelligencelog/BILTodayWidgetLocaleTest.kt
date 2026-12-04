package com.bilhealth.bodyintelligencelog

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BILTodayWidgetLocaleTest {
    @Test
    fun acceptsEveryCanonicalAppLanguage() {
        val tags = "ar en fr es tr de it pt-BR pt-PT ur fa hi id ms ja ko zh-Hans zh-Hant ru bn vi th pl nl uk"
            .split(' ')
        assertEquals(25, tags.size)
        tags.forEach { tag ->
            assertEquals(tag, BILTodayWidgetLocale.fromCanonicalTag(tag)?.toLanguageTag())
        }
    }

    @Test
    fun rejectsNoncanonicalAndNonLanguagePayloads() {
        listOf(null, "", "pt", "pt_br", "zh", "zh-hant", "en-US", "in", true, mapOf("locale" to "ar"))
            .forEach { assertNull(BILTodayWidgetLocale.fromCanonicalTag(it)) }
    }
}
