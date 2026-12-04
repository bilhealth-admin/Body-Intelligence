package com.bilhealth.bodyintelligencelog.wear

import android.content.Context
import android.text.TextUtils
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.TextView
import com.bilhealth.bodyintelligencelog.wearlink.BILWearDiaryWire
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.NumberFormat
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

internal class BILWearDiaryFoodReview(
    context: Context,
    private val onConfirm: (BILWearDiaryWire.FoodOffer, BILWearDiaryWire.DayTicket, String) -> Unit,
) : LinearLayout(context) {
    private var snapshot: BILWearDiaryWire.FamiliarFoods? = null
    private var ticket: BILWearDiaryWire.DayTicket? = null
    private var expanded = false

    init {
        orientation = VERTICAL
        isSaveFromParentEnabled = false
        visibility = GONE
    }

    fun show(offers: BILWearDiaryWire.FamiliarFoods?, signedDay: BILWearDiaryWire.DayTicket?) {
        val available = offers?.takeIf { signedDay != null && it.items.isNotEmpty() }
        val day = signedDay.takeIf { available != null }
        if (snapshot == available && ticket == day) return
        snapshot = available
        ticket = day
        expanded = false
        showOffers()
    }

    private fun showOffers() {
        removeAllViews()
        val available = snapshot
        val day = ticket
        if (available == null || day == null) {
            visibility = GONE
            return
        }
        visibility = VISIBLE
        addButton(context.getString(R.string.bil_wear_familiar_foods)) {
            expanded = !expanded
            showOffers()
        }
        if (expanded) {
            for (offer in available.items) {
                addButton(offer.name) { reviewOffer(offer, day) }
            }
        }
    }

    private fun reviewOffer(offer: BILWearDiaryWire.FoodOffer, day: BILWearDiaryWire.DayTicket) {
        removeAllViews()
        val locale = resources.configuration.locales[0]
        val decimal = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 17 }
        val quantity = if (offer.quantity < 0.0001) {
            DecimalFormat("0.#################E0", DecimalFormatSymbols.getInstance(locale)).format(offer.quantity)
        } else decimal.format(offer.quantity)
        val amount = context.getString(R.string.bil_wear_food_portion, quantity, offer.unit)
        val date = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale)
            .format(LocalDate.parse(day.dayKey))
        addText(offer.name, 16f)
        addText(amount, 14f)
        offer.caloriesKcal?.let {
            addText(context.getString(R.string.bil_wear_calorie_value, decimal.format(it)), 14f)
        }
        addText(date, 13f)
        addText(context.getString(R.string.bil_wear_meal_type), 13f)

        val meals = RadioGroup(context).apply { orientation = VERTICAL }
        val choices = listOf(R.string.bil_wear_breakfast, R.string.bil_wear_lunch, R.string.bil_wear_dinner, R.string.bil_wear_snack)
        val mealById = choices.zip(BILWearDiaryWire.DIARY_MEAL_TYPES).associate { (label, meal) ->
            val control = RadioButton(context).apply {
                id = View.generateViewId()
                setText(label)
            }
            meals.addView(control)
            control.id to meal
        }
        addView(meals, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        val save = addButton(context.getString(R.string.bil_wear_save)) {
            mealById[meals.checkedRadioButtonId]?.let { onConfirm(offer, day, it) }
        }.apply { isEnabled = false }
        meals.setOnCheckedChangeListener { _, checked -> save.isEnabled = checked in mealById }
        addButton(context.getString(R.string.bil_wear_cancel)) { showOffers() }
    }

    private fun addText(value: String, size: Float) {
        addView(TextView(context).apply {
            text = value
            textSize = size
        }, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
    }

    private fun addButton(label: String, action: () -> Unit): Button =
        Button(context).also {
            it.text = label
            it.isAllCaps = false
            it.maxLines = 2
            it.ellipsize = TextUtils.TruncateAt.END
            it.setOnClickListener { action() }
            addView(it, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        }

    private companion object {
        const val MATCH_PARENT = LayoutParams.MATCH_PARENT
        const val WRAP_CONTENT = LayoutParams.WRAP_CONTENT
    }
}
