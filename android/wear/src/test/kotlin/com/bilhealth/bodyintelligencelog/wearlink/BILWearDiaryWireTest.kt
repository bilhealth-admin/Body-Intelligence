package com.bilhealth.bodyintelligencelog.wearlink

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BILWearDiaryWireTest {
    private val requestId = "1489f53c-ba21-4349-9e5d-c65b8823b780"
    private val watchId = "8e17669e-a0fd-4f11-92a6-7fdc4196012f"
    private val epoch = "0123456789abcdef0123456789abcdef"
    private val dayStart = 1_787_528_400_000L
    private val dayEnd = dayStart + 86_400_000
    private val expires = dayStart + 60_000L

    @Test
    fun nutritionCapabilityAppearsOnlyOnPairAndRefresh() {
        val ticket = requireNotNull(BILWearDiaryWire.parseReply(binding().toString())?.ticket)
        val pair = request("pair", null)
        assertTrue(requireNotNull(BILWearDiaryWire.parseRequest(pair.toString())).supportsNutrition)
        assertEquals(dayStart, pair.getLong("occurredAtMs"))
        assertTrue(requireNotNull(BILWearDiaryWire.parseRequest(request("refresh", ticket).toString())).supportsNutrition)

        pair.remove("nutritionV")
        assertFalse(requireNotNull(BILWearDiaryWire.parseRequest(pair.toString())).supportsNutrition)
        assertNull(BILWearDiaryWire.parseRequest(pair.put("nutritionV", "1").toString()))
        val water = request("water", ticket, 250)
        assertFalse(water.has("nutritionV"))
        assertFalse(requireNotNull(BILWearDiaryWire.parseRequest(water.toString())).supportsNutrition)
        assertNull(BILWearDiaryWire.parseRequest(water.put("nutritionV", 1).toString()))
        assertNull(BILWearDiaryWire.parseRequest(water.removeCapability().put("amountMl", 100).toString()))
    }

    @Test
    fun typedNutritionIsAcceptedOnlyOnLiveBindings() {
        val body = nutrition().put("remainingKcal", -126).put("carbsGrams", 0).put("proteinGrams", 21.5)
        for (status in listOf("paired", "ready")) {
            val reply = BILWearDiaryWire.parseReply(binding(status).put("nutrition", body).toString())
            val values = requireNotNull(reply?.nutrition)
            assertEquals(expires, values.expiresAtMs)
            assertEquals(-126L, values.remainingKcal)
            assertEquals(0.0, values.carbsGrams)
            assertEquals(21.5, values.proteinGrams)
            assertNull(values.fatGrams)
            assertNotNull(reply.ticket)
        }
        for (status in listOf("stored", "retry", "rejected")) {
            val terminal = binding(status)
            assertNull(BILWearDiaryWire.parseReply(terminal.put("nutrition", body).toString()))
        }
    }

    @Test
    fun malformedEmptyOrOutOfDayNutritionIsRejected() {
        val malformed = listOf(
            nutrition(),
            nutrition().put("retiredOwner", "x").put("remainingKcal", 0),
            nutrition().put("remainingKcal", 53.25),
            nutrition().put("remainingKcal", JSONObject.NULL).put("proteinGrams", 15.0),
            nutrition().put("carbsGrams", -0.25),
            nutrition().put("fatGrams", "22"),
            nutrition().put("proteinGrams", "Infinity").put("remainingKcal", 0),
            nutrition().put("remainingKcal", 0).put("expiresAtMs", 0),
            nutrition().put("remainingKcal", 0).put("expiresAtMs", dayEnd + 1),
        )
        for (values in malformed) {
            assertNull(values.toString(), BILWearDiaryWire.parseReply(binding().put("nutrition", values).toString()))
        }
        assertNotNull(BILWearDiaryWire.parseReply(
            binding().put("nutrition", nutrition().put("fatGrams", 0).put("expiresAtMs", dayEnd)).toString(),
        ))
    }

    @Test
    fun fullNutritionBodyCannotHydrateADurableBinding() {
        val live = binding().put("nutrition", nutrition().put("remainingKcal", 987_672))
        assertNull(BILWearDiaryWire.parsePersistedBinding(live.toString()))
        val reply = requireNotNull(BILWearDiaryWire.parseReply(live.toString()))
        val durable = requireNotNull(BILWearDiaryWire.persistedBindingBody(reply))
        assertFalse(JSONObject(durable).has("nutrition"))
        assertFalse(durable.contains("987672"))
        val restored = requireNotNull(BILWearDiaryWire.parsePersistedBinding(durable))
        assertEquals(reply.ticket, restored.ticket)
        assertNull(restored.nutrition)
        assertNotNull(BILWearDiaryWire.parsePersistedBinding(binding().toString()))
    }

    @Test
    fun quickCalorieCapabilityRequiresExactNegotiationAndLiveTicket() {
        val pair = request("pair", null)
        val old = JSONObject(pair.toString()).apply { remove("quickCalorieV") }
        assertTrue(requireNotNull(BILWearDiaryWire.parseRequest(pair.toString())).supportsQuickCalories)
        assertFalse(requireNotNull(BILWearDiaryWire.parseRequest(old.toString())).supportsQuickCalories)
        assertNull(BILWearDiaryWire.parseRequest(pair.put("quickCalorieV", true).toString()))
        assertNull(BILWearDiaryWire.parseReply(binding().put("quickCalorieV", "1").toString()))
        val live = binding("ready").put("quickCalorieV", 1).toString()
        val ticket = requireNotNull(BILWearDiaryWire.parseReply(live)?.ticket)
        assertTrue(requireNotNull(BILWearDiaryWire.parseRequest(request("refresh", ticket).toString())).supportsQuickCalories)
        assertTrue(ticket.quickCalories)
        assertFalse(requireNotNull(BILWearDiaryWire.parseReply(binding().toString())?.ticket).quickCalories)
        val durable = requireNotNull(BILWearDiaryWire.persistedBindingBody(requireNotNull(BILWearDiaryWire.parseReply(live))))
        assertTrue(requireNotNull(BILWearDiaryWire.parsePersistedBinding(durable)?.ticket).quickCalories)
        for (status in listOf("stored", "rejected", "retry")) {
            assertNull(BILWearDiaryWire.parseReply(binding(status).put("quickCalorieV", 1).toString()))
        }
    }

    @Test
    fun calorieConfirmationMustMatchCurrentTicketAndRemainInItsDay() {
        val ticket = requireNotNull(BILWearDiaryWire.parseReply(binding().put("quickCalorieV", 1).toString())?.ticket)
        assertTrue(ticket.acceptsCalorieConfirmation(ticket, dayStart))
        assertTrue(ticket.acceptsCalorieConfirmation(ticket, dayEnd - 1))
        assertFalse(ticket.acceptsCalorieConfirmation(ticket, dayStart - 1))
        assertFalse(ticket.acceptsCalorieConfirmation(ticket, dayEnd))
        assertFalse(ticket.acceptsCalorieConfirmation(null, dayStart))
        assertFalse(ticket.acceptsCalorieConfirmation(ticket.copy(signedTicket = "stale"), dayStart))
        assertFalse(ticket.acceptsCalorieConfirmation(ticket.copy(epoch = "abcdef0123456789abcdef0123456789"), dayStart))
        val withoutCapability = ticket.copy(quickCalories = false)
        assertFalse(withoutCapability.acceptsCalorieConfirmation(withoutCapability, dayStart))
    }

    @Test
    fun calorieActionCarriesActualTimeAndMealButNoNutritionOrCapability() {
        val ticket = requireNotNull(BILWearDiaryWire.parseReply(binding().put("quickCalorieV", 1).toString())?.ticket)
        for ((amount, meal) in listOf(1 to "breakfast", 135 to "lunch", 400 to "dinner", 10000 to "snack")) {
            val body = BILWearDiaryWire.makeRequest(
                requestId, watchId, "calories", dayStart + 5, ticket, null,
                amountKcal = amount, mealType = meal,
            )
            val request = requireNotNull(BILWearDiaryWire.parseRequest(body))
            assertEquals(requestId, request.id)
            assertEquals("calories", request.type)
            assertFalse(request.supportsQuickCalories)
            assertFalse(request.supportsNutrition)
            val payload = JSONObject(body)
            assertEquals(dayStart + 5, payload.getLong("occurredAtMs"))
            assertEquals(ticket.signedTicket, payload.getString("dayTicket"))
            assertEquals(amount, payload.getInt("amountKcal"))
            assertEquals(meal, payload.getString("mealType"))
            assertFalse(payload.has("amountMl"))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("amountMl", 250).toString()))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("quickCalorieV", 1).toString()))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("nutritionV", 1).toString()))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("proteinGrams", 0).toString()))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("amountKcal", 10001).toString()))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("amountKcal", 0).toString()))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("amountKcal", 4.5).toString()))
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("mealType", "other").toString()))
        }
    }

    @Test
    fun familiarFoodCapabilityNegotiatesOnPairAndRefreshOnly() {
        val pair = request("pair", null)
        val ticket = requireNotNull(BILWearDiaryWire.parseReply(binding().toString())?.ticket)
        val refresh = request("refresh", ticket)
        for (handshake in listOf(pair, refresh)) {
            assertTrue(requireNotNull(BILWearDiaryWire.parseRequest(handshake.toString())).supportsFamiliarFood)
            handshake.remove("familiarFoodV")
            assertFalse(requireNotNull(BILWearDiaryWire.parseRequest(handshake.toString())).supportsFamiliarFood)
            assertNull(BILWearDiaryWire.parseRequest(handshake.put("familiarFoodV", "1").toString()))
        }
        assertNull(BILWearDiaryWire.parseRequest(request("water", ticket, 250).put("familiarFoodV", 1).toString()))
    }

    @Test
    fun validMultibyteOffersFitOnlyOnTheBoundedReplyRoute() {
        val symbol = String(Character.toChars(0x1F34E))
        val food = foodOffer().put("name", symbol.repeat(100)).put("unit", symbol.repeat(24))
            .put("offerTicket", "o".repeat(512)).put("caloriesKcal", 0)
        val items = org.json.JSONArray().apply { repeat(5) { put(food) } }
        val body = binding().put("familiarFoods", familiarItems(items)).toString()
        val wire = body.encodeToByteArray()
        assertTrue(wire.size > 4096)
        assertNull(BILWearDiaryWire.decode(wire))
        assertEquals(body, BILWearDiaryWire.decodeReply(wire))
        val offered = requireNotNull(BILWearDiaryWire.parseReply(body)?.familiarFoods)
        assertEquals(5, offered.items.size)
        val item = offered.items.first()
        assertEquals(symbol.repeat(100), item.name)
        assertEquals(symbol.repeat(24), item.unit)
        assertEquals(0.0, item.caloriesKcal)
        assertTrue(offered.accepts(item, expires - 1))
        assertFalse(offered.accepts(item, expires))
        assertFalse(offered.accepts(item.copy(quantity = item.quantity + 1), expires - 1))
        assertNull(BILWearDiaryWire.decodeReply(ByteArray(16_385) { 65 }))
    }

    @Test
    fun invalidOffersAndDurableLiveOfferRepliesAreRejected() {
        val amountAndName = foodOffer()
        val badOffers = listOf(
            foodOffer().put("name", " "),
            foodOffer().put("name", "a".repeat(101)),
            foodOffer().put("unit", "u".repeat(25)),
            foodOffer().put("quantity", 0),
            foodOffer().put("quantity", 100001),
            foodOffer().put("quantity", "1"),
            foodOffer().put("caloriesKcal", -1),
            foodOffer().put("offerTicket", "t".repeat(513)),
            foodOffer().put("owner", "unexpected"),
        )
        for (bad in badOffers) {
            assertNull(bad.toString(), BILWearDiaryWire.parseReply(binding().put("familiarFoods", familiarItems(bad)).toString()))
        }
        val live = binding("ready").put("familiarFoods", familiarItems(amountAndName)).toString()
        assertNotNull(BILWearDiaryWire.parseReply(live))
        assertNull(BILWearDiaryWire.parsePersistedBinding(live))
        val saved = requireNotNull(BILWearDiaryWire.persistedBindingBody(requireNotNull(BILWearDiaryWire.parseReply(live))))
        assertFalse(saved.contains("familiarFoods"))
        assertFalse(saved.contains("oats"))
        assertFalse(saved.contains("offer-key"))
        assertNotNull(BILWearDiaryWire.parsePersistedBinding(saved))
        for (status in listOf("stored", "rejected", "retry")) {
            assertNull(BILWearDiaryWire.parseReply(binding(status).put("familiarFoods", familiarItems(amountAndName)).toString()))
        }
        val tooMany = org.json.JSONArray().apply { repeat(6) { put(amountAndName) } }
        assertNull(BILWearDiaryWire.parseReply(binding().put("familiarFoods", familiarItems(tooMany)).toString()))
        val invalidExpiry = familiarItems(amountAndName).put("expiresAtMs", dayEnd + 1)
        assertNull(BILWearDiaryWire.parseReply(binding().put("familiarFoods", invalidExpiry).toString()))
        val empty = familiarItems(org.json.JSONArray())
        assertTrue(requireNotNull(BILWearDiaryWire.parseReply(binding().put("familiarFoods", empty).toString())?.familiarFoods)
            .items.isEmpty())
    }

    @Test
    fun confirmedFoodActionContainsOnlyTheOpaqueOfferAndMeal() {
        val ticket = requireNotNull(BILWearDiaryWire.parseReply(binding().toString())?.ticket)
        val body = BILWearDiaryWire.makeRequest(
            requestId, watchId, "food", dayStart + 9, ticket, null, mealType = "lunch", offerTicket = "offer-key",
        )
        val allowed = setOf("v", "type", "id", "watchId", "epoch", "dayKey", "dayTicket", "occurredAtMs",
            "offerTicket", "mealType")
        val actual = JSONObject(body)
        assertEquals(allowed, actual.keys().asSequence().toSet())
        assertEquals(requestId, requireNotNull(BILWearDiaryWire.parseRequest(body)).id)
        assertEquals("offer-key", actual.getString("offerTicket"))
        assertEquals("lunch", actual.getString("mealType"))
        assertEquals(dayStart + 9, actual.getLong("occurredAtMs"))
        for (unrequested in listOf("name", "nutrition", "quantity", "amountKcal", "amountMl", "familiarFoodV")) {
            assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put(unrequested, 1).toString()))
        }
        assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("mealType", "other").toString()))
        assertNull(BILWearDiaryWire.parseRequest(JSONObject(body).put("offerTicket", "").toString()))
    }

    private fun foodOffer() =
        JSONObject().put("name", "oats").put("quantity", 1.25).put("unit", "cup").put("offerTicket", "offer-key")

    private fun familiarItems(one: JSONObject) = familiarItems(org.json.JSONArray().put(one))

    private fun familiarItems(items: org.json.JSONArray) = JSONObject().put("expiresAtMs", expires).put("items", items)

    private fun request(type: String, ticket: BILWearDiaryWire.DayTicket?, amount: Int? = null) =
        JSONObject(BILWearDiaryWire.makeRequest(requestId, watchId, type, dayStart, ticket, amount))

    private fun nutrition() = JSONObject().put("expiresAtMs", expires)

    private fun binding(status: String = "paired") =
        JSONObject().put("v", 1).put("id", requestId).put("watchId", watchId).put("status", status)
            .put("epoch", epoch).put("dayKey", "2026-08-24")
            .put("dayStartsAtMs", dayStart).put("dayEndsAtMs", dayEnd)
            .put("dayTicket", "signed-ticket").put("waterMl", 500)

    private fun JSONObject.removeCapability() = apply { remove("nutritionV") }
}
