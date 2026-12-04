package com.bilhealth.bodyintelligencelog

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class BILTodayWidgetChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "bil/today_widget")

    init {
        BILTodayWidgetDisplay.clear(context)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "publishToday" -> result.success(BILTodayWidgetDisplay.publish(context, call.arguments))
                "clearToday" -> result.success(BILTodayWidgetDisplay.clear(context))
                "setLocale" -> result.success(BILTodayWidgetDisplay.setLocale(context, call.arguments))
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        BILTodayWidgetDisplay.clear(context)
    }
}
