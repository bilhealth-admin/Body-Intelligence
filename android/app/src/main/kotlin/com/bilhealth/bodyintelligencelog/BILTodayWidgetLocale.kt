package com.bilhealth.bodyintelligencelog

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

internal object BILTodayWidgetLocale {
    private const val PREFERENCES = "bil.today_widget.presentation"
    private const val LANGUAGE = "language_tag"
    private val supportedTags = setOf(
        "ar", "en", "fr", "es", "tr", "de", "it", "pt-BR", "pt-PT", "ur", "fa", "hi", "id",
        "ms", "ja", "ko", "zh-Hans", "zh-Hant", "ru", "bn", "vi", "th", "pl", "nl", "uk",
    )

    fun fromCanonicalTag(value: Any?): Locale? =
        (value as? String)?.takeIf(supportedTags::contains)?.let(Locale::forLanguageTag)

    fun preferred(context: Context): Locale? =
        fromCanonicalTag(context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).getString(LANGUAGE, null))

    fun save(context: Context, argument: Any?): Boolean {
        if (fromCanonicalTag(argument) == null) return false
        val tag = argument as String
        val preferences = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
        return preferences.getString(LANGUAGE, null) == tag || preferences.edit().putString(LANGUAGE, tag).commit()
    }

    fun displayContext(context: Context, snapshotLanguage: Locale?): Context {
        val locale = preferred(context) ?: snapshotLanguage ?: return context
        return context.createConfigurationContext(Configuration(context.resources.configuration).apply {
            setLocale(locale)
        })
    }
}
