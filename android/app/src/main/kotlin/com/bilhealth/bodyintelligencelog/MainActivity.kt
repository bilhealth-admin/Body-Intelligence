package com.bilhealth.bodyintelligencelog

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import android.os.Build
import android.os.Bundle
import android.provider.ContactsContract
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.WindowCompat
import androidx.fragment.app.Fragment
import androidx.fragment.app.FragmentFactory
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque

class MainActivity : FlutterFragmentActivity() {
    private var communityTranslationBridge: BILCommunityTranslationBridge? = null
    private var speechBridge: BILSpeechBridge? = null
    private var textToSpeechBridge: BILTextToSpeechBridge? = null
    private var micSoundBridge: BILMicSoundBridge? = null
    private var healthBridge: BILGlobalHealthBridge? = null
    private var playIntegrityBridge: BILPlayIntegrityBridge? = null
    private var pushChannel: MethodChannel? = null
    private var todayWidgetChannel: BILTodayWidgetChannel? = null
    private var wearDiaryChannel: BILWearDiaryPhoneChannel? = null
    private var appLockChannel: BILAppLockChannel? = null
    private val appCredentialLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            appLockChannel?.onCredentialResult(result.resultCode)
        }
    private var pushPermissionResult: MethodChannel.Result? = null
    private val pushPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            val pending = pushPermissionResult
            pushPermissionResult = null
            if (pending != null) {
                if (granted) pushProvider.requestToken(pending)
                else pending.error("push_permission_denied", null, null)
            }
        }
    private data class RemotePushTap(val deepLink: String?, val outboxId: String?) {
        fun channelPayload() = mapOf("deepLink" to deepLink, "outboxId" to outboxId)
    }

    private val pendingRemotePushDeepLinks = ArrayDeque<RemotePushTap>()
    private var remotePushDeliveryInFlight = false
    private val speechPermissionLauncher: ActivityResultLauncher<String> =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            speechBridge?.onMicrophonePermissionResult(granted)
        }
    private val pushProvider: BILPushProvider by lazy {
        BILFirebasePushProvider(applicationContext)
    }
    private val healthPermissionLauncher: ActivityResultLauncher<Set<String>> =
        registerForActivityResult(BILGlobalHealthBridge.permissionContract(this)) { granted ->
            healthBridge?.onPermissionsResult(granted)
        }
    private var pendingContactResult: io.flutter.plugin.common.MethodChannel.Result? = null
    private val contactPickerLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { response ->
            val result = pendingContactResult
            pendingContactResult = null
            if (response.resultCode != Activity.RESULT_OK || response.data?.data == null) {
                result?.success(null)
                return@registerForActivityResult
            }
            val uri = response.data!!.data!!
            try {
                contentResolver.query(
                    uri,
                    arrayOf(
                        ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                        ContactsContract.CommonDataKinds.Phone.NUMBER,
                    ),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (!cursor.moveToFirst()) {
                        result?.success(null)
                    } else {
                        result?.success(
                            mapOf(
                                "name" to (cursor.getString(0) ?: ""),
                                "phone" to (cursor.getString(1) ?: ""),
                            ),
                        )
                    }
                } ?: result?.success(null)
            } catch (_: SecurityException) {
                result?.error("contact_access_denied", null, null)
            } catch (_: Exception) {
                result?.error("contact_picker_failed", null, null)
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT == Build.VERSION_CODES.O && savedInstanceState != null) {
            // AndroidX can restore the stock fragment saved by an earlier app version.
            val fallback = supportFragmentManager.fragmentFactory
            supportFragmentManager.fragmentFactory = object : FragmentFactory() {
                override fun instantiate(classLoader: ClassLoader, className: String): Fragment =
                    if (className == FlutterFragment::class.java.name) Api26FlutterFragment()
                    else fallback.instantiate(classLoader, className)
            }
        }
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            // Configure the native window before the first frame. Flutter
            // continues to handle system-bar icons and content insets.
            WindowCompat.enableEdgeToEdge(window)
        }
    }

    override fun createFlutterFragment(): FlutterFragment {
        val stock = super.createFlutterFragment()
        if (Build.VERSION.SDK_INT != Build.VERSION_CODES.O) return stock
        return Api26FlutterFragment().apply { arguments = stock.arguments }
    }

    override fun onStop() {
        communityTranslationBridge?.stopForBackground()
        super.onStop()
    }

    override fun onPostResume() {
        super.onPostResume()
        appLockChannel?.onResume()
    }

    override fun onPause() {
        appLockChannel?.onPause()
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        todayWidgetChannel = BILTodayWidgetChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        wearDiaryChannel = BILWearDiaryPhoneChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        appLockChannel = BILAppLockChannel(this, flutterEngine.dartExecutor.binaryMessenger) {
            appCredentialLauncher.launch(it)
        }
        BILSettingsSymbolsBridge.register(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bil/ads_privacy")
            .setMethodCallHandler { call, result ->
                if (call.method != "adMobQaIdentity") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                @Suppress("DEPRECATION")
                val metadata = packageManager.getApplicationInfo(
                    packageName, PackageManager.GET_META_DATA,
                ).metaData
                result.success(mapOf(
                    "packageName" to packageName,
                    "appId" to metadata?.getString("com.google.android.gms.ads.APPLICATION_ID"),
                ))
            }
        io.flutter.plugin.common.MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "bil/launch",
        ).setMethodCallHandler { call, result ->
            if (call.method == "ready") {
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        speechBridge = BILSpeechBridge(this, flutterEngine.dartExecutor.binaryMessenger) {
            speechPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
        }
        textToSpeechBridge = BILTextToSpeechBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        micSoundBridge = BILMicSoundBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        healthBridge = BILGlobalHealthBridge(this, flutterEngine.dartExecutor.binaryMessenger, healthPermissionLauncher)
        playIntegrityBridge = BILPlayIntegrityBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        BILSystemCryptoBridge(flutterEngine.dartExecutor.binaryMessenger)
        communityTranslationBridge = BILCommunityTranslationBridge(flutterEngine.dartExecutor.binaryMessenger)
        captureRemotePushIntent(intent)
        pushChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PUSH_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "providerStatus" -> result.success(pushProvider.status())
                    "existingPermissionToken" -> {
                        val permissionGranted =
                            Build.VERSION.SDK_INT < 33 ||
                                ContextCompat.checkSelfPermission(
                                    this,
                                    Manifest.permission.POST_NOTIFICATIONS,
                                ) == PackageManager.PERMISSION_GRANTED
                        if (!permissionGranted) {
                            result.success(null)
                        } else {
                            pushProvider.requestToken(result)
                        }
                    }
                    "requestToken" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                        ) {
                            if (pushPermissionResult != null) {
                                result.error("push_request_in_progress", null, null)
                            } else {
                                pushPermissionResult = result
                                pushPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            }
                        } else {
                            pushProvider.requestToken(result)
                        }
                    }
                    "deleteToken" -> pushProvider.deleteToken(result)
                    "takeInitialPayload" -> {
                        val payloads = pendingRemotePushDeepLinks.map { it.channelPayload() }
                        pendingRemotePushDeepLinks.clear()
                        result.success(payloads)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        io.flutter.plugin.common.MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bil/contact_picker").setMethodCallHandler { call, result ->
            when (call.method) {
                "pick" -> {
                    if (pendingContactResult != null) {
                        result.error("contact_picker_in_progress", null, null)
                    } else {
                        pendingContactResult = result
                        contactPickerLauncher.launch(
                            Intent(
                                Intent.ACTION_PICK,
                                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                            ),
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
        // Optional Android BLE is withheld until physical-device validation.
        // Do not register a channel that could request removed permissions.
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureRemotePushIntent(intent)
        deliverNextRemotePushTap()
    }

    private fun deliverNextRemotePushTap() {
        if (remotePushDeliveryInFlight) return
        val payload = pendingRemotePushDeepLinks.peekFirst() ?: return
        val channel = pushChannel ?: return
        remotePushDeliveryInFlight = true
        channel.invokeMethod(
            "notificationTap",
            payload.channelPayload(),
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    remotePushDeliveryInFlight = false
                    if (result == true && pendingRemotePushDeepLinks.peekFirst() == payload) {
                        pendingRemotePushDeepLinks.removeFirst()
                        deliverNextRemotePushTap()
                    }
                }

                override fun error(
                    errorCode: String,
                    errorMessage: String?,
                    errorDetails: Any?,
                ) {
                    remotePushDeliveryInFlight = false
                }

                override fun notImplemented() {
                    remotePushDeliveryInFlight = false
                }
            },
        )
    }

    private fun captureRemotePushIntent(intent: Intent?) {
        remotePushTap(intent)?.let { payload ->
            enqueueRemotePushDeepLink(payload)
            intent?.removeExtra(REMOTE_PUSH_DEEP_LINK_EXTRA)
            intent?.removeExtra(REMOTE_PUSH_OUTBOX_ID_EXTRA)
        }
    }

    private fun enqueueRemotePushDeepLink(payload: RemotePushTap) {
        if (pendingRemotePushDeepLinks.contains(payload)) return
        if (pendingRemotePushDeepLinks.size >= MAX_PENDING_PUSH_TAPS) return
        pendingRemotePushDeepLinks.addLast(payload)
    }

    private fun remotePushTap(intent: Intent?): RemotePushTap? {
        if (intent == null) return null
        val deepLink = runCatching { intent.getStringExtra(REMOTE_PUSH_DEEP_LINK_EXTRA) }
            .getOrNull()
            ?.trim()
            ?.takeIf { it.isNotEmpty() && it.length <= MAX_PUSH_PAYLOAD_LENGTH }
            ?.takeIf {
                runCatching { android.net.Uri.parse(it).scheme.equals("bil", ignoreCase = true) }
                    .getOrDefault(false)
            }
        // Preserve the difference between an old push and an invalid new ID.
        val outboxId = if (intent.hasExtra(REMOTE_PUSH_OUTBOX_ID_EXTRA)) {
            runCatching { intent.getStringExtra(REMOTE_PUSH_OUTBOX_ID_EXTRA) }
                .getOrNull()?.takeIf { it.length <= 64 }.orEmpty()
        } else {
            null
        }
        return if (deepLink == null && outboxId == null) null else RemotePushTap(deepLink, outboxId)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        appLockChannel?.dispose()
        appLockChannel = null
        wearDiaryChannel?.dispose()
        wearDiaryChannel = null
        todayWidgetChannel?.dispose()
        todayWidgetChannel = null
        communityTranslationBridge?.dispose()
        communityTranslationBridge = null
        speechBridge?.dispose()
        speechBridge = null
        textToSpeechBridge?.dispose()
        textToSpeechBridge = null
        micSoundBridge?.dispose()
        micSoundBridge = null
        pendingContactResult?.error("activity_disposed", null, null)
        pendingContactResult = null
        healthBridge?.dispose()
        healthBridge = null
        playIntegrityBridge?.dispose()
        playIntegrityBridge = null
        pushPermissionResult?.error("activity_disposed", null, null)
        pushPermissionResult = null
        pushChannel?.setMethodCallHandler(null)
        pushChannel = null
        pendingRemotePushDeepLinks.clear()
        remotePushDeliveryInFlight = false
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        private const val PUSH_CHANNEL = "bil/push"
        internal const val REMOTE_PUSH_DEEP_LINK_EXTRA = "deep_link"
        internal const val REMOTE_PUSH_OUTBOX_ID_EXTRA = "outbox_id"
        internal const val MAX_PUSH_PAYLOAD_LENGTH = 512
        private const val MAX_PENDING_PUSH_TAPS = 32
    }
}
