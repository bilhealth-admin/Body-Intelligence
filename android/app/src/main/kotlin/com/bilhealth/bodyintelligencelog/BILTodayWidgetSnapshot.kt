package com.bilhealth.bodyintelligencelog

import java.time.LocalDate
import java.time.format.DateTimeParseException
import java.util.Locale

internal data class BILTodayWidgetSnapshot(
    val locale: Locale,
    val generatedAtUtcMs: Long,
    val expiresAtUtcMs: Long,
    val remainingKcal: Int?,
    val carbsGrams: Double?,
    val proteinGrams: Double?,
    val fatGrams: Double?,
    val waterAmount: Double?,
    val waterUnit: WaterUnit?,
) {
    enum class WaterUnit { ML, FL_OZ }

    fun isFresh(nowUtcMs: Long): Boolean = nowUtcMs in generatedAtUtcMs until expiresAtUtcMs

    companion object {
        private const val MAX_AGE_MS = 15 * 60 * 1000L
        private const val MAX_VALUE = 1_000_000
        private val DAY_KEY = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")
        private val LOCALE_TAG = Regex("[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8}){0,4}")

        fun parse(raw: Any?, nowUtcMs: Long): BILTodayWidgetSnapshot? {
            val fields = raw as? Map<*, *> ?: return null
            if (fields["version"] != 1 || fields["homeScreenExposureAcknowledged"] != true) return null
            val dayKey = fields["dayKey"] as? String ?: return null
            if (!DAY_KEY.matches(dayKey) || !isCivilDate(dayKey)) return null
            val localeTag = fields["localeTag"] as? String ?: return null
            if (!LOCALE_TAG.matches(localeTag)) return null
            val locale = Locale.forLanguageTag(localeTag)
            if (locale.language.isEmpty()) return null

            val generated = readInteger(fields["generatedAtUtcMs"]) ?: return null
            val expires = readInteger(fields["expiresAtUtcMs"]) ?: return null
            if (generated <= 0 || nowUtcMs !in generated until expires || expires - generated > MAX_AGE_MS) return null

            val remaining = readInteger(fields["remainingKcal"])
            if (fields["remainingKcal"] != null &&
                (remaining == null || remaining !in -MAX_VALUE.toLong()..MAX_VALUE.toLong())
            ) {
                return null
            }
            val carbs = readQuantity(fields["carbsGrams"])
            val protein = readQuantity(fields["proteinGrams"])
            val fat = readQuantity(fields["fatGrams"])
            val water = readQuantity(fields["waterAmount"])
            if ((fields["carbsGrams"] != null && carbs == null) ||
                (fields["proteinGrams"] != null && protein == null) ||
                (fields["fatGrams"] != null && fat == null) ||
                (fields["waterAmount"] != null && water == null)
            ) return null
            val unit = when (fields["waterUnit"]) {
                "ml" -> WaterUnit.ML
                "fl_oz" -> WaterUnit.FL_OZ
                null -> null
                else -> return null
            }
            if (water != null && unit == null) return null
            if (remaining == null && carbs == null && protein == null && fat == null && water == null) return null
            return BILTodayWidgetSnapshot(locale, generated, expires, remaining?.toInt(), carbs, protein, fat, water, unit)
        }

        private fun isCivilDate(value: String): Boolean = try {
            LocalDate.parse(value)
            true
        } catch (_: DateTimeParseException) {
            false
        }

        private fun readInteger(value: Any?): Long? = when (value) {
            is Int -> value.toLong()
            is Long -> value
            else -> null
        }

        private fun readQuantity(value: Any?): Double? =
            (value as? Number)?.toDouble()?.takeIf { it.isFinite() && it in 0.0..MAX_VALUE.toDouble() }
    }
}
