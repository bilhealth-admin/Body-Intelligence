package com.bilhealth.bodyintelligencelog

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BILTodayWidgetSnapshotTest {
    private val now = 1_800_000_000_000L
    private val snapshot = mapOf(
        "version" to 1,
        "homeScreenExposureAcknowledged" to true,
        "dayKey" to "2026-12-03",
        "localeTag" to "ar-JO",
        "generatedAtUtcMs" to now,
        "expiresAtUtcMs" to now + 60_000,
        "remainingKcal" to -20,
        "waterAmount" to 0,
        "waterUnit" to "ml",
    )

    @Test
    fun requiresExplicitConsentAndKnownContractVersion() {
        assertNull(BILTodayWidgetSnapshot.parse(snapshot - "homeScreenExposureAcknowledged", now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("homeScreenExposureAcknowledged" to false), now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("version" to 2), now))
    }

    @Test
    fun keepsZeroAndSignedKcalAndLeavesUnavailableMacrosAbsent() {
        val parsed = requireNotNull(BILTodayWidgetSnapshot.parse(snapshot, now))
        assertEquals("ar-JO", parsed.locale.toLanguageTag())
        assertEquals(-20, parsed.remainingKcal)
        assertEquals(0.0, requireNotNull(parsed.waterAmount), 0.0)
        assertEquals(BILTodayWidgetSnapshot.WaterUnit.ML, parsed.waterUnit)
        assertNull(parsed.carbsGrams)
        assertNull(parsed.proteinGrams)
        assertNull(parsed.fatGrams)
    }

    @Test
    fun expiresOnTheBoundaryAndRejectsFutureOrUnboundedData() {
        val parsed = requireNotNull(BILTodayWidgetSnapshot.parse(snapshot, now))
        assertTrue(parsed.isFresh(now + 59_999))
        assertFalse(parsed.isFresh(now + 60_000))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot, now + 60_000))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot, now - 1))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("expiresAtUtcMs" to now + 900_001), now))
    }

    @Test
    fun rejectsInvalidDatesLocalesUnitsAndMeasurements() {
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("dayKey" to "2026-02-31"), now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("localeTag" to "invalid locale"), now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot - "waterUnit", now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("waterUnit" to "cup"), now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("proteinGrams" to Double.NaN), now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot + ("waterAmount" to -1.0), now))
        assertNull(BILTodayWidgetSnapshot.parse(snapshot - "waterAmount" - "remainingKcal", now))
        val imperial = requireNotNull(BILTodayWidgetSnapshot.parse(snapshot + mapOf("waterAmount" to 2.5, "waterUnit" to "fl_oz"), now))
        assertEquals(2.5, requireNotNull(imperial.waterAmount), 0.0)
        assertEquals(BILTodayWidgetSnapshot.WaterUnit.FL_OZ, imperial.waterUnit)
    }
}
