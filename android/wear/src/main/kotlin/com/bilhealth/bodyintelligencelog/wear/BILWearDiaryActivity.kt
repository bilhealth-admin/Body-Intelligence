package com.bilhealth.bodyintelligencelog.wear

import android.app.Activity
import android.app.AlertDialog
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.DialogInterface
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputFilter
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import android.widget.Toast
import com.bilhealth.bodyintelligencelog.wearlink.BILWearDiaryWire
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import java.text.NumberFormat
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

class BILWearDiaryWatchService : WearableListenerService() {
    override fun onMessageReceived(message: MessageEvent) {
        if (message.path == BILWearDiaryWire.REPLY_PATH) {
            val body = BILWearDiaryWire.decodeReply(message.data) ?: return
            BILWearDiaryWatchState.receive(applicationContext, message.sourceNodeId, body)
        }
    }
}

class BILWearDiaryActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private val expiry = Runnable { render() }
    private lateinit var summary: TextView
    private lateinit var nutritionSummary: TextView
    private lateinit var foodReview: BILWearDiaryFoodReview
    private var resumed = false
    private lateinit var status: TextView
    private lateinit var pair: Button
    private lateinit var refresh: Button
    private lateinit var calories: Button
    private var calorieDialog: AlertDialog? = null
    private lateinit var retry: Button
    private val waterButtons = mutableListOf<Button>()
    private var startingPair = false
    private var sendingId: String? = null
    private var notice: Int? = null
    private val changed: () -> Unit = {
        runOnUiThread {
            notice = null
            render()
        }
    }

    private val clearOnPrivacyBoundary = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            BILWearDiaryWatchState.setPreviewVisible(changed, false)
            render()
            BILWearDiaryWatchState.setPreviewVisible(changed, resumed && hasWindowFocus())
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val actions = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), dp(24), dp(24), dp(24))
        }
        setContentView(ScrollView(this).apply {
            isFillViewport = true
            addView(actions)
        })
        summary = actions.addText(16f)
        nutritionSummary = actions.addText(13f).apply {
            isSaveEnabled = false
            visibility = View.GONE
        }
        status = actions.addText(13f)
        pair = actions.addButton(getString(R.string.bil_wear_pair)) { findPhoneAndPair() }
        refresh = actions.addButton(getString(R.string.bil_wear_refresh)) { enqueueBound("refresh") }
        retry = actions.addButton(getString(R.string.bil_wear_retry)) { sendPending() }
        calories = actions.addButton(getString(R.string.bil_wear_quick_calories)) { startCalorieReview() }
        for (amount in BILWearDiaryWire.WATER_PRESETS) {
            waterButtons += actions.addButton(getString(R.string.bil_wear_log_amount, number(amount))) {
                enqueueBound("water", amount)
            }
        }
        foodReview = BILWearDiaryFoodReview(this, ::confirmFamiliarFood)
        actions.addView(foodReview, LinearLayout.LayoutParams(-1, -2))
        render()
    }

    override fun onStart() {
        super.onStart()
        BILWearDiaryWatchState.attach(changed)
        render()
        sendPending()
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        val filter = IntentFilter(Intent.ACTION_SCREEN_OFF).apply {
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(clearOnPrivacyBoundary, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(clearOnPrivacyBoundary, filter)
        }
        BILWearDiaryWatchState.setPreviewVisible(changed, hasWindowFocus())
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!::foodReview.isInitialized) return
        BILWearDiaryWatchState.setPreviewVisible(changed, resumed && hasFocus)
        render()
    }

    override fun onPause() {
        resumed = false
        calorieDialog?.dismiss()
        unregisterReceiver(clearOnPrivacyBoundary)
        BILWearDiaryWatchState.setPreviewVisible(changed, false)
        showNutrition(null)
        foodReview.show(null, null)
        super.onPause()
    }

    override fun onStop() {
        BILWearDiaryWatchState.detach(changed)
        handler.removeCallbacks(expiry)
        super.onStop()
    }

    private fun render() {
        if (isFinishing || isDestroyed) return
        handler.removeCallbacks(expiry)
        val state = BILWearDiaryWatchState.state(applicationContext)
        val now = System.currentTimeMillis()
        val hasPending = state?.pending != null
        val ticket = state?.binding?.ticket?.takeIf { it.validAt(now) && !state.needsPhoneRefresh }
        val waterMl = state?.binding?.waterMl
        summary.text = when {
            ticket != null && waterMl != null -> getString(R.string.bil_wear_today_water, number(waterMl))
            state?.binding != null -> getString(R.string.bil_wear_refresh_prompt)
            else -> getString(R.string.bil_wear_pair_prompt)
        }
        val preview = BILWearDiaryWatchState.currentPreview(applicationContext, now)
        val nutrition = preview.nutrition?.takeIf { ticket != null }
        val foods = preview.familiarFoods?.takeIf { ticket != null && !hasPending }
        showNutrition(nutrition)
        foodReview.show(foods, ticket)
        if (ticket != null) {
            val nextExpiry = listOfNotNull(nutrition?.expiresAtMs, foods?.expiresAtMs, ticket.endMs).min()
            handler.postDelayed(expiry, nextExpiry - now)
        }
        val message = notice ?: when (state?.status) {
            "pending" -> R.string.bil_wear_pending
            "stored" -> R.string.bil_wear_stored
            "caloriesStored", "entryStored" -> R.string.bil_wear_calories_stored
            "rejected" -> when (state.reason) {
                "diary_closed" -> R.string.bil_wear_reopen_diary
                "food_changed" -> R.string.bil_wear_food_changed
                "invalid_ticket" -> R.string.bil_wear_refresh_prompt
                "pairing_window_closed" -> R.string.bil_wear_pair_prompt
                "request_from_future" -> R.string.bil_wear_check_clock
                else -> R.string.bil_wear_rejected
            }
            "retry" -> R.string.bil_wear_waiting_connection
            "paired" -> R.string.bil_wear_paired
            else -> if (state == null) R.string.bil_wear_local_unavailable else null
        }
        status.text = message?.let { getString(it) }.orEmpty()
        status.visibility = if (message == null) View.GONE else View.VISIBLE
        pair.visibility = if (state?.binding == null) View.VISIBLE else View.GONE
        pair.isEnabled = state != null && !hasPending && !startingPair
        refresh.visibility = if (state?.binding != null) View.VISIBLE else View.GONE
        refresh.isEnabled = !hasPending
        retry.visibility = if (hasPending) View.VISIBLE else View.GONE
        retry.isEnabled = sendingId == null
        calories.visibility = if (ticket?.quickCalories == true) View.VISIBLE else View.GONE
        calories.isEnabled = !hasPending
        for (button in waterButtons) {
            button.visibility = if (state?.binding != null) View.VISIBLE else View.GONE
            button.isEnabled = ticket != null && !hasPending
        }
    }

    private fun showNutrition(nutrition: BILWearDiaryWire.Nutrition?) {
        if (nutrition == null) {
            nutritionSummary.text = ""
            nutritionSummary.visibility = View.GONE
            return
        }
        val locale = resources.configuration.locales[0]
        val grams = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 1 }
        val energy = NumberFormat.getIntegerInstance(locale)
        val lines = listOfNotNull(
            nutrition.remainingKcal?.let { getString(R.string.bil_wear_remaining, energy.format(it)) },
            nutrition.carbsGrams?.let { getString(R.string.bil_wear_carbs, grams.format(it)) },
            nutrition.proteinGrams?.let { getString(R.string.bil_wear_protein, grams.format(it)) },
            nutrition.fatGrams?.let { getString(R.string.bil_wear_fat, grams.format(it)) },
        )
        nutritionSummary.text = lines.joinToString("\n")
        nutritionSummary.visibility = View.VISIBLE
    }

    private fun confirmFamiliarFood(
        offer: BILWearDiaryWire.FoodOffer,
        day: BILWearDiaryWire.DayTicket,
        meal: String,
    ) {
        val peer = BILWearDiaryWatchState.state(applicationContext)?.binding?.peer ?: return
        val pending = BILWearDiaryWatchState.queue(
            applicationContext, peer, "food", System.currentTimeMillis(),
            mealType = meal, reviewedTicket = day, reviewedFood = offer,
        )
        notice = if (pending == null) R.string.bil_wear_food_changed else null
        if (pending == null) foodReview.show(null, null)
        render()
        if (pending != null) sendPending()
    }

    private fun startCalorieReview() {
        if (calorieDialog != null || !mayConfirmCalories()) return
        val state = BILWearDiaryWatchState.state(applicationContext) ?: return
        val binding = state.binding ?: return
        if (state.pending != null || state.needsPhoneRefresh ||
            !binding.ticket.acceptsCalorieConfirmation(binding.ticket, System.currentTimeMillis())
        ) return

        val mealLabels = listOf(
            R.string.bil_wear_breakfast, R.string.bil_wear_lunch, R.string.bil_wear_dinner, R.string.bil_wear_snack,
        ).map(::getString)
        val amountField = EditText(this).apply {
            hint = getString(R.string.bil_wear_calorie_amount)
            inputType = InputType.TYPE_CLASS_NUMBER
            filters = arrayOf(InputFilter.LengthFilter(5))
            setSingleLine()
            isSaveEnabled = false
        }
        val mealField = Spinner(this).apply {
            val labels = listOf(getString(R.string.bil_wear_meal_type)) + mealLabels
            adapter = ArrayAdapter(this@BILWearDiaryActivity, android.R.layout.simple_spinner_item, labels).apply {
                setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
            }
            isSaveEnabled = false
        }
        val fields = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), 0, dp(16), 0)
            addView(amountField, LinearLayout.LayoutParams(-1, -2))
            addView(mealField, LinearLayout.LayoutParams(-1, -2))
        }
        val dialog = showCalorieDialog(
            AlertDialog.Builder(this)
                .setTitle(R.string.bil_wear_quick_calories)
                .setView(ScrollView(this).apply { addView(fields) })
                .setPositiveButton(R.string.bil_wear_confirm, null)
                .setNegativeButton(R.string.bil_wear_cancel, null),
        )
        dialog.getButton(DialogInterface.BUTTON_POSITIVE).setOnClickListener {
            val amount = amountField.text.toString().toIntOrNull()
            val meal = mealField.selectedItemPosition - 1
            if (amount == null || amount !in 1..BILWearDiaryWire.MAX_QUICK_CALORIES) {
                val range = number(1) + "–" + number(BILWearDiaryWire.MAX_QUICK_CALORIES)
                amountField.error = getString(R.string.bil_wear_calorie_value, range)
            } else if (meal !in mealLabels.indices) {
                Toast.makeText(this, R.string.bil_wear_meal_type, Toast.LENGTH_SHORT).show()
            } else {
                dialog.dismiss()
                showCalorieReview(binding, amount, BILWearDiaryWire.DIARY_MEAL_TYPES[meal], mealLabels[meal])
            }
        }
    }

    private fun showCalorieReview(binding: BILWearDiaryWatchState.Binding, amount: Int, meal: String, label: String) {
        val formatter = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
            .withLocale(resources.configuration.locales[0])
        val date = formatter.format(LocalDate.parse(binding.ticket.dayKey))
        val energy = getString(R.string.bil_wear_calorie_value, number(amount))
        showCalorieDialog(
            AlertDialog.Builder(this)
                .setTitle(R.string.bil_wear_quick_calories)
                .setMessage(listOf(energy, label, date).joinToString("\n"))
                .setNegativeButton(R.string.bil_wear_cancel, null)
                .setPositiveButton(R.string.bil_wear_save) { _, _ ->
                    if (!mayConfirmCalories()) return@setPositiveButton
                    val pending = BILWearDiaryWatchState.queue(
                        applicationContext, binding.peer, "calories", System.currentTimeMillis(),
                        amount = amount, mealType = meal, reviewedTicket = binding.ticket,
                    )
                    notice = if (pending == null) R.string.bil_wear_refresh_prompt else null
                    render()
                    if (pending != null) sendPending()
                },
        )
    }

    private fun showCalorieDialog(builder: AlertDialog.Builder): AlertDialog =
        builder.create().also { dialog ->
            calorieDialog = dialog
            dialog.setOnDismissListener { if (calorieDialog === dialog) calorieDialog = null }
            dialog.show()
            dialog.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }

    private fun mayConfirmCalories(): Boolean {
        val keyguard = getSystemService(KeyguardManager::class.java) ?: return false
        return resumed && !keyguard.isDeviceLocked && !keyguard.isKeyguardLocked
    }

    private fun findPhoneAndPair() {
        if (startingPair) return
        notice = null
        val pressedAt = System.currentTimeMillis()
        startingPair = true
        render()
        try {
            Wearable.getCapabilityClient(this)
                .getCapability(BILWearDiaryWire.PHONE_CAPABILITY, CapabilityClient.FILTER_REACHABLE)
                .addOnCompleteListener { result ->
                    startingPair = false
                    if (isFinishing || isDestroyed) return@addOnCompleteListener
                    val nodes = if (result.isSuccessful) result.result.nodes else emptySet()
                    val phone = nodes.singleOrNull()
                    notice = when {
                        phone != null && BILWearDiaryWatchState.queue(applicationContext, phone.id, "pair", pressedAt) != null -> null
                        nodes.size > 1 -> R.string.bil_wear_multiple_phones
                        phone != null -> R.string.bil_wear_local_unavailable
                        else -> R.string.bil_wear_phone_unreachable
                    }
                    render()
                    if (notice == null) sendPending()
                }
        } catch (_: RuntimeException) {
            startingPair = false
            notice = R.string.bil_wear_phone_unreachable
            render()
        }
    }

    private fun enqueueBound(type: String, amount: Int? = null) {
        val peer = BILWearDiaryWatchState.state(applicationContext)?.binding?.peer ?: return
        val pending = BILWearDiaryWatchState.queue(applicationContext, peer, type, System.currentTimeMillis(), amount)
        notice = if (pending == null) R.string.bil_wear_local_unavailable else null
        render()
        if (pending != null) sendPending()
    }

    private fun sendPending() {
        if (sendingId != null) return
        val pending = BILWearDiaryWatchState.state(applicationContext)?.pending ?: return
        val id = pending.request.id
        sendingId = id
        notice = null
        render()
        try {
            Wearable.getMessageClient(applicationContext)
                .sendMessage(pending.peer, BILWearDiaryWire.REQUEST_PATH, pending.body.encodeToByteArray())
                .addOnCompleteListener { result ->
                    sendingId = null
                    if (!result.isSuccessful) BILWearDiaryWatchState.deliveryFailed(applicationContext, id)
                    render()
                }
        } catch (_: RuntimeException) {
            sendingId = null
            BILWearDiaryWatchState.deliveryFailed(applicationContext, id)
            render()
        }
    }

    private fun number(value: Int) =
        NumberFormat.getIntegerInstance(resources.configuration.locales[0]).format(value)

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density + 0.5f).toInt()

    private fun LinearLayout.addText(size: Float) = TextView(this@BILWearDiaryActivity).also {
        it.textSize = size
        it.gravity = Gravity.CENTER
        it.setPadding(0, 0, 0, dp(8))
        addView(it, LinearLayout.LayoutParams(-1, -2))
    }

    private fun LinearLayout.addButton(label: String, onTap: () -> Unit) = Button(this@BILWearDiaryActivity).also {
        it.text = label
        it.isAllCaps = false
        it.setOnClickListener { onTap() }
        addView(it, LinearLayout.LayoutParams(-1, -2))
    }
}
