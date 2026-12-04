package com.bilhealth.bodyintelligencelog.wear

import android.app.KeyguardManager
import android.content.Context
import android.os.PowerManager
import com.bilhealth.bodyintelligencelog.wearlink.BILWearDiaryWire
import org.json.JSONException
import org.json.JSONObject
import java.util.UUID

/** Device-local paired state. Never stores a BIL account identifier or authenticates by itself. */
internal object BILWearDiaryWatchState {
    private const val PREFERENCES = "bil.wearable_diary.watch_transport"
    private const val STATE = "state"
    private val guard = Any()
    private var listener: (() -> Unit)? = null
    private var previewEnabled = false
    private var preview = LivePreview()

    data class LivePreview(
        val nutrition: BILWearDiaryWire.Nutrition? = null,
        val familiarFoods: BILWearDiaryWire.FamiliarFoods? = null,
    )

    data class Binding(val peer: String, val body: String, val ticket: BILWearDiaryWire.DayTicket, val waterMl: Int?)
    data class Pending(val peer: String, val body: String, val request: BILWearDiaryWire.Request)
    data class State(val watchId: String, val binding: Binding? = null, val pending: Pending? = null,
                     val status: String = "idle", val reason: String? = null) {
        val needsPhoneRefresh: Boolean
            get() = reason in setOf("invalid_ticket", "diary_closed", "owner_unavailable")
    }

    fun attach(callback: () -> Unit) = synchronized(guard) {
        listener = callback
        previewEnabled = false
        preview = LivePreview()
    }

    fun detach(callback: () -> Unit) = synchronized(guard) {
        if (listener === callback) {
            listener = null
            previewEnabled = false
            preview = LivePreview()
        }
    }

    fun setPreviewVisible(callback: () -> Unit, visible: Boolean) = synchronized(guard) {
        if (listener === callback) {
            previewEnabled = visible
            if (!visible) preview = LivePreview()
        }
    }

    fun currentPreview(context: Context, nowMs: Long): LivePreview = synchronized(guard) {
        preview = if (previewMayBeShown(context)) {
            LivePreview(
                nutrition = preview.nutrition?.takeIf { nowMs < it.expiresAtMs },
                familiarFoods = preview.familiarFoods?.takeIf { nowMs < it.expiresAtMs },
            )
        } else LivePreview()
        preview
    }

    private fun previewMayBeShown(context: Context): Boolean {
        if (!previewEnabled) return false
        val keyguard = context.getSystemService(KeyguardManager::class.java) ?: return false
        val power = context.getSystemService(PowerManager::class.java) ?: return false
        return power.isInteractive && !keyguard.isDeviceLocked && !keyguard.isKeyguardLocked
    }

    fun state(context: Context): State? = synchronized(guard) { readState(context) }

    fun queue(
        context: Context,
        peer: String,
        type: String,
        nowMs: Long,
        amount: Int? = null,
        mealType: String? = null,
        reviewedTicket: BILWearDiaryWire.DayTicket? = null,
        reviewedFood: BILWearDiaryWire.FoodOffer? = null,
    ): Pending? = synchronized(guard) {
        val state = readState(context) ?: return null
        if (state.pending != null || !BILWearDiaryWire.validPeer(peer)) return null
        val binding = state.binding
        when (type) {
            "pair" -> if (binding != null) return null
            "refresh" -> if (binding?.peer != peer) return null
            "water" -> if (binding == null || binding.peer != peer || state.needsPhoneRefresh ||
                !binding.ticket.validAt(nowMs) ||
                amount !in BILWearDiaryWire.WATER_PRESETS
            ) return null
            "calories" -> if (binding == null || binding.peer != peer || state.needsPhoneRefresh ||
                !binding.ticket.acceptsCalorieConfirmation(reviewedTicket, nowMs) ||
                amount == null || amount !in 1..BILWearDiaryWire.MAX_QUICK_CALORIES ||
                mealType !in BILWearDiaryWire.DIARY_MEAL_TYPES
            ) return null
            "food" -> if (binding == null || binding.peer != peer || state.needsPhoneRefresh ||
                binding.ticket != reviewedTicket || !binding.ticket.validAt(nowMs) ||
                mealType !in BILWearDiaryWire.DIARY_MEAL_TYPES || reviewedFood == null ||
                !previewMayBeShown(context) || preview.familiarFoods?.accepts(reviewedFood, nowMs) != true
            ) return null
            else -> return null
        }
        val id = UUID.randomUUID().toString()
        val body = BILWearDiaryWire.makeRequest(
            id, state.watchId, type, nowMs, binding?.ticket,
            amountMl = amount.takeIf { type == "water" },
            amountKcal = amount.takeIf { type == "calories" },
            mealType = mealType,
            offerTicket = reviewedFood?.offerTicket,
        )
        val request = BILWearDiaryWire.parseRequest(body) ?: return null
        val pending = Pending(peer, body, request)
        if (!save(context, state.copy(pending = pending, status = "pending"))) return null
        if (type != "water") preview = LivePreview()
        pending
    }

    fun deliveryFailed(context: Context, id: String) {
        change(context) { state ->
            state.takeIf { it.pending?.request?.id == id }?.copy(status = "retry")
        }
    }

    fun receive(context: Context, peer: String, body: String) {
        val reply = BILWearDiaryWire.parseReply(body) ?: return
        var acceptedPreview: LivePreview? = null
        change(context, onSaved = {
            acceptedPreview?.let { preview = it }
        }) { state ->
            val pending = state.pending ?: return@change null
            if (pending.peer != peer || pending.request.id != reply.id || state.watchId != reply.watchId) {
                return@change null
            }
            val binding = state.binding
            when (reply.status) {
                "paired", "ready" -> {
                    val isPair = reply.status == "paired" && pending.request.type == "pair" && binding == null
                    val ticket = reply.ticket ?: return@change null
                    val isRefresh = reply.status == "ready" && pending.request.type == "refresh" &&
                        binding != null && binding.peer == peer && binding.ticket.epoch == ticket.epoch
                    if ((!isPair && !isRefresh) ||
                        (ticket.quickCalories && !pending.request.supportsQuickCalories)
                    ) return@change null
                    val durableBody = BILWearDiaryWire.persistedBindingBody(reply) ?: return@change null
                    preview = LivePreview()
                    val now = System.currentTimeMillis()
                    if (ticket.validAt(now) && previewMayBeShown(context)) {
                        acceptedPreview = LivePreview(
                            nutrition = reply.nutrition?.takeIf {
                                pending.request.supportsNutrition && it.expiresAtMs > now
                            },
                            familiarFoods = reply.familiarFoods?.takeIf {
                                pending.request.supportsFamiliarFood && it.expiresAtMs > now
                            },
                        )
                    }
                    state.copy(binding = Binding(peer, durableBody, ticket, ticket.waterMl), pending = null,
                        status = reply.status, reason = null)
                }
                "stored" -> {
                    if (pending.request.type in setOf("calories", "food")) {
                        if (reply.dayKey != null || reply.waterMl != null) return@change null
                        preview = LivePreview()
                        return@change state.copy(pending = null, status = "entryStored", reason = null)
                    }
                    if (pending.request.type != "water") return@change null
                    val refreshed = binding?.copy(
                        waterMl = reply.waterMl?.takeIf { reply.dayKey == binding.ticket.dayKey },
                    )
                    state.copy(binding = refreshed, pending = null, status = "stored", reason = null)
                }
                "rejected" -> {
                    preview = LivePreview()
                    val remainingBinding = if (reply.reason == "pairing_required" && binding?.peer == peer) {
                        null
                    } else binding
                    state.copy(binding = remainingBinding, pending = null, status = "rejected", reason = reply.reason)
                }
                "retry" -> {
                    preview = LivePreview()
                    state.copy(status = "retry")
                }
                else -> null
            }
        }
    }

    private fun change(context: Context, onSaved: () -> Unit = {}, update: (State) -> State?) {
        val callback = synchronized(guard) {
            val current = readState(context) ?: return
            val next = update(current) ?: return
            if (save(context, next)) onSaved()
            listener
        }
        callback?.invoke()
    }

    private fun readState(context: Context): State? {
        val raw = preferences(context).getString(STATE, null)
        if (raw == null) {
            val created = State(UUID.randomUUID().toString())
            return created.takeIf { save(context, it) }
        }
        return try {
            val data = JSONObject(raw)
            val watchId = data.getString("watchId")
            if (!BILWearDiaryWire.validId(watchId)) return null
            val binding = data.optJSONObject("binding")?.let { row ->
                val peer = row.getString("peer")
                val body = row.getString("body")
                val reply = BILWearDiaryWire.parsePersistedBinding(body) ?: return null
                if (!BILWearDiaryWire.validPeer(peer) || reply.watchId != watchId) return null
                Binding(peer, body, reply.ticket ?: return null, row.opt("waterMl") as? Int)
            }
            val pending = data.optJSONObject("pending")?.let { row ->
                val peer = row.getString("peer")
                val body = row.getString("body")
                val request = BILWearDiaryWire.parseRequest(body) ?: return null
                if (!BILWearDiaryWire.validPeer(peer) || request.watchId != watchId) return null
                Pending(peer, body, request)
            }
            State(watchId, binding, pending, data.getString("status"), data.opt("reason") as? String)
        } catch (_: JSONException) {
            null
        }
    }

    private fun save(context: Context, state: State): Boolean {
        val body = JSONObject().put("watchId", state.watchId).put("status", state.status).put("reason", state.reason)
        state.binding?.let {
            body.put("binding", JSONObject().put("peer", it.peer).put("body", it.body).put("waterMl", it.waterMl))
        }
        state.pending?.let {
            body.put("pending", JSONObject().put("peer", it.peer).put("body", it.body))
        }
        return preferences(context).edit().putString(STATE, body.toString()).commit()
    }

    private fun preferences(context: Context) = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
}
