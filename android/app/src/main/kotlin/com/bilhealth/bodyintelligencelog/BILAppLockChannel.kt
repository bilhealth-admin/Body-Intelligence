package com.bilhealth.bodyintelligencelog

import android.app.Activity
import android.app.KeyguardManager
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.WindowManager
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Invokes system credentials. BIL receives only the result of an attempt. */
internal class BILAppLockChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val launchCredential: (Intent) -> Unit,
) {
    private class Attempt(val result: MethodChannel.Result) {
        val cancellation = CancellationSignal()
        var awaitingCredential = false
        var pendingCredential: Intent? = null
        var approvedAtMs: Long? = null
        var approvedByCredentialActivity = false
        var deadline: Runnable? = null
    }

    private val channel = MethodChannel(messenger, "bil/app_lock")
    private val keyguard = activity.getSystemService(KeyguardManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var attempt: Attempt? = null
    private var credentialActivityInFlight = false
    private var resumed = false
    private var setSecureFlag = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(keyguard?.isDeviceSecure == true)
                "credentialUsesSeparateActivity" -> result.success(Build.VERSION.SDK_INT < 30)
                "authenticate" -> {
                    val title = call.argument<String>("title")?.takeIf { it.isNotBlank() } ?: "BIL"
                    val reason = call.argument<String>("reason")
                    val credentialLabel = call.argument<String>("credentialLabel")
                    authenticate(title, reason, credentialLabel, result)
                }
                "setRecentsPrivacy" -> {
                    val hidden = call.arguments as? Boolean
                    if (hidden == null) {
                        result.error("invalid_privacy_choice", null, null)
                    } else {
                        setPrivacy(hidden)
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun onResume() {
        resumed = true
        attempt?.let { active ->
            launchPendingCredential(active)
            deliverApproval(active)
        }
    }

    fun onPause() {
        resumed = false
    }

    fun onCredentialResult(resultCode: Int) {
        if (!credentialActivityInFlight) return
        credentialActivityInFlight = false
        val active = attempt ?: return
        if (active.awaitingCredential) {
            active.awaitingCredential = false
            finish(active, resultCode == Activity.RESULT_OK, credentialActivity = true)
        }
    }

    private fun authenticate(
        title: String,
        reason: String?,
        credentialLabel: String?,
        result: MethodChannel.Result,
    ) {
        if (attempt != null || credentialActivityInFlight || !resumed || keyguard?.isDeviceSecure != true) {
            result.success(false)
            return
        }
        val active = Attempt(result)
        attempt = active
        val deadline = Runnable {
            finish(active, false)
            active.cancellation.cancel()
        }
        active.deadline = deadline
        main.postDelayed(deadline, 100_000)
        if (Build.VERSION.SDK_INT >= 28 && (Build.VERSION.SDK_INT >= 30 || !credentialLabel.isNullOrBlank())) {
            showBiometricPrompt(active, title, reason, credentialLabel)
        } else {
            showCredential(active, title, reason)
        }
    }

    @RequiresApi(28)
    private fun showBiometricPrompt(active: Attempt, title: String, reason: String?, credentialLabel: String?) {
        val builder = BiometricPrompt.Builder(activity).setTitle(title)
        if (!reason.isNullOrBlank()) builder.setDescription(reason)
        if (Build.VERSION.SDK_INT >= 30) {
            builder.setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_WEAK or BiometricManager.Authenticators.DEVICE_CREDENTIAL,
            )
        } else {
            builder.setNegativeButton(requireNotNull(credentialLabel), activity.mainExecutor) { _, _ ->
                showCredential(active, title, reason)
            }
        }
        try {
            builder.build().authenticate(active.cancellation, activity.mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        if (active.awaitingCredential || active.pendingCredential != null) return
                        finish(active, true)
                    }

                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        if (active.awaitingCredential || active.pendingCredential != null) return
                        when {
                            Build.VERSION.SDK_INT < 30 && errorCode in CREDENTIAL_FALLBACK_ERRORS ->
                                showCredential(active, title, reason)
                            else -> finish(active, false)
                        }
                    }
                },
            )
        } catch (_: RuntimeException) {
            if (Build.VERSION.SDK_INT < 30) showCredential(active, title, reason) else finish(active, false)
        }
    }

    @Suppress("DEPRECATION")
    private fun showCredential(active: Attempt, title: String, reason: String?) {
        if (attempt !== active || active.awaitingCredential || active.pendingCredential != null) return
        val intent = keyguard?.createConfirmDeviceCredentialIntent(title, reason)
        if (intent == null) {
            finish(active, false)
            return
        }
        active.pendingCredential = intent
        launchPendingCredential(active)
    }

    private fun launchPendingCredential(active: Attempt) {
        val intent = active.pendingCredential ?: return
        if (attempt !== active || !resumed) return
        active.pendingCredential = null
        active.awaitingCredential = true
        credentialActivityInFlight = true
        try {
            launchCredential(intent)
        } catch (_: RuntimeException) {
            credentialActivityInFlight = false
            active.awaitingCredential = false
            finish(active, false)
        }
    }

    private fun finish(active: Attempt, approved: Boolean, credentialActivity: Boolean = false) {
        if (active !== attempt) return
        if (!approved) {
            complete(active, false)
            return
        }
        if (active.approvedAtMs != null) return
        active.approvedByCredentialActivity = credentialActivity
        active.approvedAtMs = SystemClock.elapsedRealtime()
        deliverApproval(active)
    }

    private fun deliverApproval(active: Attempt) {
        val approvedAt = active.approvedAtMs ?: return
        if (attempt !== active || !resumed) return
        complete(active,
            SystemClock.elapsedRealtime() - approvedAt <= 3_000 && keyguard?.isDeviceSecure == true,
        )
    }

    private fun complete(active: Attempt, approved: Boolean) {
        active.deadline?.let(main::removeCallbacks)
        attempt = null
        active.result.success(mapOf(
            "approved" to approved,
            "separateCredentialActivity" to (approved && active.approvedByCredentialActivity),
        ))
    }

    private fun setPrivacy(hidden: Boolean) {
        if (Build.VERSION.SDK_INT >= 33) {
            activity.setRecentsScreenshotEnabled(!hidden)
        } else if (hidden && activity.window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE == 0) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            setSecureFlag = true
        } else if (!hidden && setSecureFlag) {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            setSecureFlag = false
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        val active = attempt ?: return
        finish(active, false)
        active.cancellation.cancel()
    }

    private companion object {
        // When biometrics are unavailable or locked out, use the secure OS PIN screen.
        val CREDENTIAL_FALLBACK_ERRORS = setOf(
            BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE,
            BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT,
            BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS,
            BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT,
            BiometricPrompt.BIOMETRIC_ERROR_LOCKOUT_PERMANENT,
        )
    }
}
