package com.bilhealth.bodyintelligencelog

import android.app.KeyguardManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import com.bilhealth.bodyintelligencelog.wearlink.BILWearDiaryWire
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailabilityLight
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class BILWearDiaryPhoneService : WearableListenerService() {
    override fun onMessageReceived(message: MessageEvent) {
        if (message.path == BILWearDiaryWire.REQUEST_PATH) {
            val body = BILWearDiaryWire.decode(message.data) ?: return
            BILWearDiaryPhoneMailbox.receive(applicationContext, message.sourceNodeId, body)
        }
    }
}

internal class BILWearDiaryPhoneChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, BILWearDiaryWire.CHANNEL)
    private val handler = Handler(Looper.getMainLooper())
    private var attached = true
    private val notifyFlutter: () -> Unit = {
        handler.post {
            if (attached) channel.invokeMethod("requestsChanged", null)
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val arguments = call.arguments as? Map<*, *>
            when (call.method) {
                "available" -> result.success(BILWearDiaryPhoneMailbox.available(context))
                "drain" -> result.success(BILWearDiaryPhoneMailbox.drain(context))
                "reply" -> BILWearDiaryPhoneMailbox.reply(
                    context, arguments?.get("peer") as? String, arguments?.get("body") as? String,
                ) { result.success(it) }
                "acknowledge" -> result.success(BILWearDiaryPhoneMailbox.acknowledge(
                    context, arguments?.get("peer") as? String, arguments?.get("id") as? String,
                ))
                else -> result.notImplemented()
            }
        }
        BILWearDiaryPhoneMailbox.attach(notifyFlutter)
        BILWearDiaryPhoneMailbox.flush(context)
    }

    fun dispose() {
        attached = false
        BILWearDiaryPhoneMailbox.detach(notifyFlutter)
        channel.setMethodCallHandler(null)
    }
}

/** Credential-encrypted local transport inbox. The owner-aware Dart transaction applies every command. */
private object BILWearDiaryPhoneMailbox {
    private const val PREFERENCES = "bil.wearable_diary.phone_transport"
    private const val REQUEST = "request/"
    private const val REPLY = "reply/"
    private const val CAPACITY = 96
    private val guard = Any()
    private val sending = mutableSetOf<String>()
    private var requestsChanged: (() -> Unit)? = null

    fun available(context: Context): Boolean = GoogleApiAvailabilityLight.getInstance()
        .isGooglePlayServicesAvailable(context) == ConnectionResult.SUCCESS

    fun attach(listener: () -> Unit) = synchronized(guard) { requestsChanged = listener }

    fun detach(listener: () -> Unit) = synchronized(guard) {
        if (requestsChanged === listener) requestsChanged = null
    }

    fun receive(context: Context, peer: String, body: String) {
        if (!BILWearDiaryWire.validPeer(peer)) return
        val request = BILWearDiaryWire.parseRequest(body) ?: return
        val listener = synchronized(guard) {
            val preferences = preferences(context)
            val key = "$REQUEST$peer/${request.id}"
            val existing = preferences.getString(key, null)
            if (existing == null) {
                if (preferences.all.keys.count { it.startsWith(REQUEST) } >= CAPACITY) return
                if (!preferences.edit().putString(key, body).commit()) return
            } else if (existing != body) {
                return
            }
            requestsChanged
        }
        listener?.invoke()
        flush(context, peer)
    }

    fun drain(context: Context): List<Map<String, String>> = synchronized(guard) {
        preferences(context).all.entries.mapNotNull { (key, value) ->
            if (!key.startsWith(REQUEST) || value !is String) return@mapNotNull null
            val peer = key.removePrefix(REQUEST).substringBefore('/')
            if (!BILWearDiaryWire.validPeer(peer) || BILWearDiaryWire.parseRequest(value) == null) return@mapNotNull null
            mapOf("peer" to peer, "body" to value)
        }
    }

    fun reply(context: Context, peer: String?, body: String?, respond: (Boolean) -> Unit) {
        if (peer == null || !BILWearDiaryWire.validPeer(peer) || body == null) return respond(false)
        val reply = BILWearDiaryWire.parseReply(body) ?: return respond(false)
        val request = synchronized(guard) {
            preferences(context).getString("$REQUEST$peer/${reply.id}", null)
                ?.let(BILWearDiaryWire::parseRequest)
        }
        if (request?.watchId != reply.watchId) return respond(false)
        if (reply.ticket != null || reply.dayKey != null || reply.waterMl != null) {
            // An authorized snapshot is never replayed from disk after a phone owner/lock change.
            val keyguard = context.getSystemService(KeyguardManager::class.java)
            if (keyguard == null || keyguard.isDeviceLocked || keyguard.isKeyguardLocked || !available(context)) {
                return respond(false)
            }
            try {
                Wearable.getMessageClient(context).sendMessage(peer, BILWearDiaryWire.REPLY_PATH, body.encodeToByteArray())
                    .addOnCompleteListener { respond(it.isSuccessful) }
            } catch (_: RuntimeException) {
                respond(false)
            }
            return
        }

        // Value-free receipts can survive process death. The receiving watch still matches the request identity.
        val accepted = synchronized(guard) {
            val preferences = preferences(context)
            val key = "$REPLY$peer/${reply.id}"
            if (!preferences.contains(key) && preferences.all.keys.count { it.startsWith(REPLY) } >= CAPACITY) {
                return@synchronized false
            }
            preferences.edit().putString(key, body).commit()
        }
        respond(accepted)
        if (accepted) flush(context, peer)
    }

    fun acknowledge(context: Context, peer: String?, id: String?): Boolean {
        if (!BILWearDiaryWire.validPeer(peer) || !BILWearDiaryWire.validId(id)) return false
        return synchronized(guard) {
            preferences(context).edit().remove("$REQUEST$peer/$id").commit()
        }
    }

    fun flush(context: Context, onlyPeer: String? = null) {
        if (!available(context)) return
        val queue = synchronized(guard) {
            preferences(context).all.entries.mapNotNull { (key, value) ->
                if (!key.startsWith(REPLY) || value !is String) return@mapNotNull null
                val peer = key.removePrefix(REPLY).substringBefore('/')
                if ((onlyPeer != null && peer != onlyPeer) || !BILWearDiaryWire.validPeer(peer) ||
                    BILWearDiaryWire.parseReply(value) == null || !sending.add(key)
                ) return@mapNotNull null
                Triple(key, peer, value)
            }
        }
        for ((key, peer, body) in queue) {
            try {
                Wearable.getMessageClient(context).sendMessage(peer, BILWearDiaryWire.REPLY_PATH, body.encodeToByteArray())
                    .addOnCompleteListener { result ->
                        synchronized(guard) {
                            sending.remove(key)
                            val stored = preferences(context)
                            if (result.isSuccessful && stored.getString(key, null) == body) {
                                stored.edit().remove(key).commit()
                            }
                        }
                    }
            } catch (_: RuntimeException) {
                synchronized(guard) { sending.remove(key) }
            }
        }
    }

    private fun preferences(context: Context) = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
}
