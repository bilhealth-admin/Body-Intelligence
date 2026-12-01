package com.bilhealth.bodyintelligencelog

import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Energy
import androidx.health.connect.client.units.Length
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Test

class BILGlobalHealthBridgeTimeZoneTest {
    private val start = Instant.parse("2026-11-28T06:30:00Z")
    private val end = Instant.parse("2026-11-28T06:31:00Z")
    private val offset = ZoneOffset.ofHours(3)
    private val metadata = Metadata.manualEntry()

    @Test
    fun supportedHealthConnectIntervalsKeepTheirRecordedStartOffset() {
        val records: List<Record> = listOf(
            StepsRecord(start, offset, end, offset, 50L, metadata),
            DistanceRecord(
                start,
                offset,
                end,
                offset,
                Length.meters(42.0),
                metadata,
            ),
            ActiveCaloriesBurnedRecord(
                start,
                offset,
                end,
                offset,
                Energy.kilocalories(3.0),
                metadata,
            ),
        )

        for (record in records) {
            assertEquals(
                "+03:00",
                healthConnectStartTimeZoneId(record, ZoneId.of("UTC")),
            )
        }
    }

    @Test
    fun missingRecordedOffsetUsesTheSuppliedDeviceZoneFallback() {
        val record = StepsRecord(start, null, end, null, 50L, metadata)

        assertEquals(
            "Asia/Amman",
            healthConnectStartTimeZoneId(record, ZoneId.of("Asia/Amman")),
        )
    }
}