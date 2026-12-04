package com.bilhealth.bodyintelligencelog

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.os.Bundle

class BILTodayAppWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        BILTodayWidgetDisplay.refresh(context)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        BILTodayWidgetDisplay.refresh(context)
    }

    override fun onDisabled(context: Context) {
        BILTodayWidgetDisplay.clear(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == BILTodayWidgetDisplay.EXPIRE_ACTION) {
            BILTodayWidgetDisplay.refresh(context)
            return
        }
        super.onReceive(context, intent)
    }
}
