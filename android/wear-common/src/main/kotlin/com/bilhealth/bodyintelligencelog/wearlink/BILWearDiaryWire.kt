package com.bilhealth.bodyintelligencelog.wearlink

import org.json.JSONException
import org.json.JSONObject
import org.json.JSONTokener
import java.time.LocalDate
import java.time.format.DateTimeParseException

internal object BILWearDiaryWire {
    const val CHANNEL = "bil/wearable_diary"
    const val REQUEST_PATH = "/bil/wearable-diary/v1/request"
    const val REPLY_PATH = "/bil/wearable-diary/v1/reply"
    const val PHONE_CAPABILITY = "bil_wear_diary_phone_v1"
    private const val MAX_REQUEST_BYTES = 4096
    private const val MAX_REPLY_BYTES = 16_384
    val WATER_PRESETS = listOf(250, 350, 500)
    val DIARY_MEAL_TYPES = listOf("breakfast", "lunch", "dinner", "snack")
    const val MAX_QUICK_CALORIES = 10_000

    private val uuid = Regex("[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
    private val peer = Regex("[A-Za-z0-9._:-]{1,128}")
    private val epoch = Regex("[0-9a-f]{32}")
    private val date = Regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")

    data class Request(
        val id: String,
        val watchId: String,
        val type: String,
        val supportsNutrition: Boolean,
        val supportsQuickCalories: Boolean,
        val supportsFamiliarFood: Boolean,
    )
    data class FoodOffer(
        val name: String,
        val quantity: Double,
        val unit: String,
        val caloriesKcal: Double?,
        val offerTicket: String,
    )
    data class FamiliarFoods(val expiresAtMs: Long, val items: List<FoodOffer>) {
        fun accepts(offer: FoodOffer, nowMs: Long): Boolean = nowMs < expiresAtMs && offer in items
    }
    data class Nutrition(
        val expiresAtMs: Long,
        val remainingKcal: Long?,
        val carbsGrams: Double?,
        val proteinGrams: Double?,
        val fatGrams: Double?,
    )
    data class DayTicket(
        val epoch: String,
        val dayKey: String,
        val startMs: Long,
        val endMs: Long,
        val signedTicket: String,
        val waterMl: Int?,
        val quickCalories: Boolean,
    ) {
        fun validAt(nowMs: Long): Boolean = nowMs in startMs until endMs

        fun acceptsCalorieConfirmation(reviewed: DayTicket?, nowMs: Long): Boolean =
            quickCalories && reviewed == this && validAt(nowMs)
    }
    data class Reply(
        val id: String,
        val watchId: String,
        val status: String,
        val reason: String?,
        val ticket: DayTicket?,
        val dayKey: String?,
        val waterMl: Int?,
        val nutrition: Nutrition?,
        val familiarFoods: FamiliarFoods?,
    )

    fun validPeer(raw: Any?): Boolean = raw is String && peer.matches(raw)
    fun validId(raw: Any?): Boolean = raw is String && uuid.matches(raw)
    fun decode(bytes: ByteArray): String? = decode(bytes, MAX_REQUEST_BYTES)

    fun decodeReply(bytes: ByteArray): String? = decode(bytes, MAX_REPLY_BYTES)

    private fun decode(bytes: ByteArray, maxBytes: Int): String? {
        if (bytes.size !in 1..maxBytes) return null
        return runCatching { bytes.decodeToString(throwOnInvalidSequence = true) }.getOrNull()
    }

    fun parseRequest(body: String): Request? {
        val objectData = parseJson(body, MAX_REQUEST_BYTES) ?: return null
        val id = objectData.id("id") ?: return null
        val watchId = objectData.id("watchId") ?: return null
        val type = objectData.opt("type") as? String ?: return null
        val common = setOf("v", "id", "watchId", "type")
        val fields = when (type) {
            "pair" -> {
                if (objectData.millis("occurredAtMs") == null) return null
                common + setOf("occurredAtMs", "nutritionV", "quickCalorieV", "familiarFoodV")
            }
            "refresh" -> {
                if (objectData.epoch() == null) return null
                common + setOf("epoch", "nutritionV", "quickCalorieV", "familiarFoodV")
            }
            "water", "calories", "food" -> {
                if (objectData.epoch() == null || objectData.dayKey() == null || objectData.signedTicket() == null ||
                    objectData.millis("occurredAtMs") == null
                ) return null
                val actionFields = when (type) {
                    "water" -> {
                        if (objectData.opt("amountMl") !in WATER_PRESETS) return null
                        setOf("amountMl")
                    }
                    "calories" -> {
                        val amount = objectData.opt("amountKcal") as? Int ?: return null
                        if (amount !in 1..MAX_QUICK_CALORIES || objectData.opt("mealType") !in DIARY_MEAL_TYPES) {
                            return null
                        }
                        setOf("amountKcal", "mealType")
                    }
                    else -> {
                        if (objectData.offerTicket() == null || objectData.opt("mealType") !in DIARY_MEAL_TYPES) {
                            return null
                        }
                        setOf("offerTicket", "mealType")
                    }
                }
                common + setOf("epoch", "dayKey", "dayTicket", "occurredAtMs") + actionFields
            }
            else -> return null
        }
        if (objectData.keys().asSequence().any { it !in fields }) return null
        val nutritionVersion = objectData.opt("nutritionV")
        val quickCalorieVersion = objectData.opt("quickCalorieV")
        val familiarFoodVersion = objectData.opt("familiarFoodV")
        if ((objectData.has("nutritionV") && nutritionVersion != 1) ||
            (objectData.has("quickCalorieV") && quickCalorieVersion != 1) ||
            (objectData.has("familiarFoodV") && familiarFoodVersion != 1)
        ) return null
        return Request(id, watchId, type, nutritionVersion == 1, quickCalorieVersion == 1, familiarFoodVersion == 1)
    }

    fun parseReply(body: String): Reply? {
        val objectData = parseJson(body, MAX_REPLY_BYTES) ?: return null
        val id = objectData.id("id") ?: return null
        val watchId = objectData.id("watchId") ?: return null
        val status = objectData.opt("status") as? String ?: return null
        if (status !in setOf("paired", "ready", "stored", "rejected", "retry")) return null
        val fields = setOf("v", "id", "watchId", "status", "reason", "epoch", "dayKey", "dayStartsAtMs",
            "dayEndsAtMs", "dayTicket", "waterMl", "nutrition", "quickCalorieV", "familiarFoods")
        if (objectData.keys().asSequence().any { it !in fields }) return null
        val reason = objectData.opt("reason")
        if (reason != null && (reason !is String || reason.length !in 1..80)) return null
        val water = objectData.opt("waterMl")
        if (water != null && (water !is Int || water < 0)) return null
        val dayKey = objectData.dayKey()
        if (objectData.has("dayKey") && dayKey == null) return null
        val quickCalorieVersion = objectData.opt("quickCalorieV")
        if (objectData.has("quickCalorieV") &&
            (quickCalorieVersion != 1 || status !in setOf("paired", "ready"))
        ) return null
        val ticket = if (status in setOf("paired", "ready")) {
            val start = objectData.millis("dayStartsAtMs") ?: return null
            val end = objectData.millis("dayEndsAtMs") ?: return null
            if (start >= end) return null
            DayTicket(objectData.epoch() ?: return null, dayKey ?: return null, start, end,
                objectData.signedTicket() ?: return null, water, quickCalorieVersion == 1)
        } else null
        val nutrition = if (objectData.has("nutrition")) {
            val dayEnd = ticket?.endMs ?: return null
            (objectData.opt("nutrition") as? JSONObject)?.nutrition(dayEnd) ?: return null
        } else null
        val familiarFoods = if (objectData.has("familiarFoods")) {
            val dayEnd = ticket?.endMs ?: return null
            (objectData.opt("familiarFoods") as? JSONObject)?.familiarFoods(dayEnd) ?: return null
        } else null
        return Reply(id, watchId, status, reason, ticket, dayKey, water, nutrition, familiarFoods)
    }

    // Serialize only the fields needed for the durable pairing and day ticket.
    fun persistedBindingBody(reply: Reply): String? {
        val ticket = reply.ticket ?: return null
        return JSONObject().put("v", 1).put("id", reply.id).put("watchId", reply.watchId)
            .put("status", reply.status).put("epoch", ticket.epoch)
            .put("dayKey", ticket.dayKey).put("dayStartsAtMs", ticket.startMs).put("dayEndsAtMs", ticket.endMs)
            .put("dayTicket", ticket.signedTicket).put("waterMl", ticket.waterMl)
            .apply { if (ticket.quickCalories) put("quickCalorieV", 1) }
            .toString()
    }

    fun parsePersistedBinding(body: String): Reply? =
        parseReply(body)?.takeIf { it.ticket != null && it.nutrition == null && it.familiarFoods == null }

    fun makeRequest(
        id: String,
        watchId: String,
        type: String,
        nowMs: Long,
        ticket: DayTicket?,
        amountMl: Int?,
        amountKcal: Int? = null,
        mealType: String? = null,
        offerTicket: String? = null,
    ): String =
        JSONObject().put("v", 1).put("type", type).put("id", id).put("watchId", watchId).apply {
            if (type != "refresh") put("occurredAtMs", nowMs)
            if (type == "pair" || type == "refresh") {
                put("nutritionV", 1)
                put("quickCalorieV", 1)
                put("familiarFoodV", 1)
            }
            if (type != "pair") put("epoch", requireNotNull(ticket).epoch)
            if (type in setOf("water", "calories", "food")) {
                requireNotNull(ticket)
                put("dayKey", ticket.dayKey)
                put("dayTicket", ticket.signedTicket)
                when (type) {
                    "water" -> put("amountMl", requireNotNull(amountMl))
                    "calories" -> put("amountKcal", requireNotNull(amountKcal)).put("mealType", requireNotNull(mealType))
                    "food" -> put("offerTicket", requireNotNull(offerTicket)).put("mealType", requireNotNull(mealType))
                }
            }
        }.toString()

    private fun parseJson(body: String, maxBytes: Int): JSONObject? {
        if (body.toByteArray().size !in 1..maxBytes) return null
        return try {
            val input = JSONTokener(body)
            val objectData = input.nextValue() as? JSONObject ?: return null
            objectData.takeIf { input.nextClean() == '\u0000' && it.opt("v") == 1 }
        } catch (_: JSONException) {
            null
        }
    }

    private fun JSONObject.id(key: String): String? = (opt(key) as? String)?.takeIf(::validId)
    private fun JSONObject.epoch(): String? = (opt("epoch") as? String)?.takeIf(epoch::matches)
    private fun JSONObject.millis(key: String): Long? = when (val value = opt(key)) {
        is Long -> value.takeIf { it > 0 }
        is Int -> value.toLong().takeIf { it > 0 }
        else -> null
    }
    private fun JSONObject.nutrition(dayEndMs: Long): Nutrition? {
        val fields = setOf("expiresAtMs", "remainingKcal", "carbsGrams", "proteinGrams", "fatGrams")
        if (keys().asSequence().any { it !in fields }) return null
        val expires = millis("expiresAtMs")?.takeIf { it <= dayEndMs } ?: return null
        val energy = when (val value = opt("remainingKcal")) {
            is Int -> value.toLong()
            is Long -> value
            else -> if (has("remainingKcal")) return null else null
        }
        val carbs = grams("carbsGrams")
        val protein = grams("proteinGrams")
        val fat = grams("fatGrams")
        if ((has("carbsGrams") && carbs == null) || (has("proteinGrams") && protein == null) ||
            (has("fatGrams") && fat == null) || (energy == null && carbs == null && protein == null && fat == null)
        ) return null
        return Nutrition(expires, energy, carbs, protein, fat)
    }

    private fun JSONObject.grams(key: String): Double? = (opt(key) as? Number)
        ?.toDouble()?.takeIf { it.isFinite() && it >= 0 }

    private fun JSONObject.familiarFoods(dayEndMs: Long): FamiliarFoods? {
        val fields = setOf("expiresAtMs", "items")
        if (keys().asSequence().any { it !in fields }) return null
        val expires = millis("expiresAtMs")?.takeIf { it <= dayEndMs } ?: return null
        val items = optJSONArray("items") ?: return null
        if (items.length() > 5) return null
        return FamiliarFoods(expires, List(items.length()) { index ->
            items.optJSONObject(index)?.foodOffer() ?: return null
        })
    }

    private fun JSONObject.foodOffer(): FoodOffer? {
        val fields = setOf("name", "quantity", "unit", "caloriesKcal", "offerTicket")
        if (keys().asSequence().any { it !in fields }) return null
        val name = foodLabel("name", 100) ?: return null
        val unit = foodLabel("unit", 24) ?: return null
        val quantity = (opt("quantity") as? Number)?.toDouble()?.takeIf { it > 0 && it <= 100_000 }
            ?: return null
        val calories = grams("caloriesKcal")
        if (has("caloriesKcal") && calories == null) return null
        return FoodOffer(name, quantity, unit, calories, offerTicket() ?: return null)
    }

    private fun JSONObject.foodLabel(key: String, maxPoints: Int): String? = (opt(key) as? String)?.takeIf {
        it.isNotBlank() && it.codePointCount(0, it.length) <= maxPoints &&
            it.codePoints().noneMatch { point -> point in 0xD800..0xDFFF }
    }

    private fun JSONObject.offerTicket(): String? = (opt("offerTicket") as? String)?.takeIf {
        it.length in 1..512 && it.all { character -> character in '!'..'~' }
    }

    private fun JSONObject.signedTicket(): String? = (opt("dayTicket") as? String)?.takeIf {
        it.length in 1..2048 && it.all { character -> character in '!'..'~' }
    }
    private fun JSONObject.dayKey(): String? {
        val key = (opt("dayKey") as? String)?.takeIf(date::matches) ?: return null
        return try {
            LocalDate.parse(key)
            key
        } catch (_: DateTimeParseException) {
            null
        }
    }
}
