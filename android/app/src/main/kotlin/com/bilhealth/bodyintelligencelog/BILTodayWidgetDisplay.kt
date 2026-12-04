package com.bilhealth.bodyintelligencelog

import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import java.text.DateFormat
import java.text.NumberFormat
import java.util.Date
import kotlin.math.ceil

/** Called on the main thread by the widget receiver and Flutter platform channel. */
internal object BILTodayWidgetDisplay {
    const val EXPIRE_ACTION = "com.bilhealth.bodyintelligencelog.action.EXPIRE_TODAY_WIDGET"
    private const val MIN_SUMMARY_WIDTH = 156
    private const val MIN_SUMMARY_HEIGHT = 126

    private val handler = Handler(Looper.getMainLooper())
    private var current: BILTodayWidgetSnapshot? = null
    private var registeredContext: Context? = null
    private val clearOnPrivacyBoundary = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            clear(context)
        }
    }

    fun publish(context: Context, arguments: Any?): Boolean {
        val snapshot = BILTodayWidgetSnapshot.parse(arguments, System.currentTimeMillis())
        if (snapshot == null || !mayExposeOnScreen(context)) {
            clear(context)
            return false
        }
        val manager = AppWidgetManager.getInstance(context)
        if (widgetIds(context, manager).isEmpty()) {
            forget(context)
            return true
        }

        val appContext = context.applicationContext
        return try {
            forget(appContext)
            if (!scheduleClear(appContext, snapshot)) {
                clear(appContext)
                return false
            }
            current = snapshot
            refresh(appContext)
            true
        } catch (_: RuntimeException) {
            clear(appContext)
            false
        }
    }

    fun clear(context: Context): Boolean {
        forget(context)
        // Replace the complete RemoteViews payload so the host does not reuse old text.
        return try {
            render(context, null)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    fun refresh(context: Context) {
        val snapshot = current
        if (snapshot != null && (!snapshot.isFresh(System.currentTimeMillis()) || !mayExposeOnScreen(context))) {
            clear(context)
        } else {
            render(context, snapshot)
        }
    }

    fun setLocale(context: Context, languageTag: Any?): Boolean {
        if (!BILTodayWidgetLocale.save(context, languageTag)) return false
        return try {
            refresh(context)
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    private fun mayExposeOnScreen(context: Context): Boolean {
        val keyguard = context.getSystemService(KeyguardManager::class.java) ?: return false
        val power = context.getSystemService(PowerManager::class.java) ?: return false
        return power.isInteractive && !keyguard.isKeyguardLocked && !keyguard.isDeviceLocked
    }

    private fun scheduleClear(context: Context, snapshot: BILTodayWidgetSnapshot): Boolean {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return false
        val delayMs = snapshot.expiresAtUtcMs - System.currentTimeMillis()
        if (delayMs <= 0) return false
        val alarmIntent = expiryIntent(context, PendingIntent.FLAG_IMMUTABLE) ?: return false
        val filter = IntentFilter(Intent.ACTION_SCREEN_OFF).apply {
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(clearOnPrivacyBoundary, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(clearOnPrivacyBoundary, filter)
        }
        registeredContext = context
        // This alarm also gives a new app process a chance to replace the host's cached view.
        alarm.setAndAllowWhileIdle(
            AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + delayMs,
            alarmIntent,
        )
        return handler.postDelayed({ refresh(context) }, delayMs)
    }

    private fun forget(context: Context) {
        current = null
        handler.removeCallbacksAndMessages(null)
        registeredContext?.let { registered ->
            registered.unregisterReceiver(clearOnPrivacyBoundary)
            registeredContext = null
        }
        expiryIntent(context, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)?.let { pending ->
            context.getSystemService(AlarmManager::class.java)?.cancel(pending)
            pending.cancel()
        }
    }

    private fun expiryIntent(context: Context, flags: Int): PendingIntent? = PendingIntent.getBroadcast(
        context,
        0,
        Intent(context, BILTodayAppWidgetProvider::class.java).setAction(EXPIRE_ACTION),
        flags,
    )

    private fun widgetIds(context: Context, manager: AppWidgetManager): IntArray = manager.getAppWidgetIds(
        ComponentName(context, BILTodayAppWidgetProvider::class.java),
    )

    private fun render(context: Context, snapshot: BILTodayWidgetSnapshot?) {
        val manager = AppWidgetManager.getInstance(context)
        val localized = BILTodayWidgetLocale.displayContext(context, snapshot?.locale)
        val fontScale = context.resources.configuration.fontScale.coerceAtLeast(1f)
        val requiredWidth = ceil(MIN_SUMMARY_WIDTH * fontScale).toInt()
        val requiredHeight = 48 + ceil((MIN_SUMMARY_HEIGHT - 48) * fontScale).toInt()
        for (widgetId in widgetIds(context, manager)) {
            val options = manager.getAppWidgetOptions(widgetId)
            val wideEnough = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) >= requiredWidth
            val tallEnough = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) >= requiredHeight
            val category = options.getInt(
                AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY,
                AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN,
            )
            val isHome = category == AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
            val hasKeyguardOptOut = Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA ||
                ((manager.getAppWidgetInfo(widgetId)?.widgetCategory ?: 0) and
                    AppWidgetProviderInfo.WIDGET_CATEGORY_NOT_KEYGUARD) != 0
            val canShowSummary = wideEnough && tallEnough && isHome && hasKeyguardOptOut
            val views = when {
                !canShowSummary -> shortcuts(localized, R.layout.bil_today_app_widget)
                snapshot == null -> shortcuts(localized, R.layout.bil_today_app_widget_unavailable)
                else -> summary(localized, snapshot)
            }
            manager.updateAppWidget(widgetId, views)
        }
    }

    private fun shortcuts(context: Context, layout: Int): RemoteViews =
        RemoteViews(context.packageName, layout).apply {
            localize(context)
            if (layout == R.layout.bil_today_app_widget_unavailable) {
                setTextViewText(R.id.bil_widget_details_message, context.getString(R.string.bil_today_widget_details))
            }
        }

    private fun summary(localized: Context, snapshot: BILTodayWidgetSnapshot): RemoteViews {
        val views = RemoteViews(localized.packageName, R.layout.bil_today_app_widget_summary)
        views.localize(localized)
        val locale = localized.resources.configuration.locales[0]
        val number = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 1 }
        val integer = NumberFormat.getIntegerInstance(locale)
        val remaining = snapshot.remainingKcal?.let {
            localized.getString(R.string.bil_today_widget_remaining, integer.format(it))
        }
        val macros = listOfNotNull(
            snapshot.carbsGrams?.let { localized.getString(R.string.bil_today_widget_carbs, number.format(it)) },
            snapshot.proteinGrams?.let { localized.getString(R.string.bil_today_widget_protein, number.format(it)) },
            snapshot.fatGrams?.let { localized.getString(R.string.bil_today_widget_fat, number.format(it)) },
        ).joinToString(" · ").ifEmpty { null }
        val water = snapshot.waterAmount?.let { amount ->
            val unit = when (snapshot.waterUnit) {
                BILTodayWidgetSnapshot.WaterUnit.ML -> R.string.bil_today_widget_water_ml
                BILTodayWidgetSnapshot.WaterUnit.FL_OZ -> R.string.bil_today_widget_water_fl_oz
                null -> return@let null
            }
            localized.getString(unit, number.format(amount))
        }
        val updated = DateFormat.getTimeInstance(DateFormat.SHORT, locale)
            .format(Date(snapshot.generatedAtUtcMs))

        views.setMetric(R.id.bil_widget_remaining, remaining)
        views.setMetric(R.id.bil_widget_macros, macros)
        views.setMetric(R.id.bil_widget_water, water)
        views.setMetric(R.id.bil_widget_updated, localized.getString(R.string.bil_today_widget_updated, updated))
        return views
    }

    private fun RemoteViews.setMetric(id: Int, text: String?) {
        // Hosts can reapply actions to an existing layout; omitted values must be erased.
        setTextViewText(id, text.orEmpty())
        setViewVisibility(id, if (text == null) View.GONE else View.VISIBLE)
    }

    private fun RemoteViews.localize(context: Context) {
        setInt(android.R.id.background, "setLayoutDirection", context.resources.configuration.layoutDirection)
        setTextViewText(R.id.bil_widget_open_today, context.getString(R.string.bil_today_widget_day))
        setTextViewText(R.id.bil_widget_open_water, context.getString(R.string.bil_today_widget_water))
        setOnClickPendingIntent(R.id.bil_widget_open_today, open(context, "bil://daily-log"))
        setOnClickPendingIntent(R.id.bil_widget_open_water, open(context, "bil://daily-log/water"))
    }

    private fun open(context: Context, link: String): PendingIntent {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(link), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)
    }
}
