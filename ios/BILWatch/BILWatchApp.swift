import SwiftUI

@main
struct BILWatchApp: App {
  @StateObject private var session = BILWatchSession()
  @Environment(\.scenePhase) private var phase
  @State private var launchDestination = BILWatchDiaryLaunch.diary
  @State private var launchTrigger = UUID()

  var body: some Scene {
    WindowGroup {
      BILWatchWaterView(session: session, launchDestination: launchDestination, launchTrigger: launchTrigger)
        .onAppear { session.foregroundChanged(phase == .active) }
        .onChange(of: phase) { value in session.foregroundChanged(value == .active) }
        .onOpenURL { url in
          guard let destination = BILWatchDiaryLaunch(url: url) else { return }
          launchDestination = destination
          launchTrigger = UUID()
        }
    }
    .backgroundTask(.watchConnectivity) { await session.receiveBackgroundTransfers() }
  }
}

private struct BILWatchWaterView: View {
  @ObservedObject var session: BILWatchSession
  let launchDestination: BILWatchDiaryLaunch
  let launchTrigger: UUID
  @Environment(\.scenePhase) private var phase
  @Environment(\.locale) private var locale
  @State private var now = Date()
  @State private var showCalories = false
  @State private var calorieTicket: BILWearableDiaryTicket?
  @State private var foodSelection: BILWatchFoodSelection?
  private let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(spacing: 12) {
          Text("BIL").font(.headline).accessibilityAddTraits(.isHeader)
            .id(BILWatchDiaryLaunch.diary.anchor)
          nutritionSection
          familiarFoodSection
          Text("watch.water").font(.title3).accessibilityAddTraits(.isHeader)
            .id(BILWatchDiaryLaunch.water.anchor)
          if !session.storageReady {
            Text("watch.storage_unavailable").font(.footnote)
            Button("watch.retry") { session.resume() }
          } else {
            if let ticket = session.state.ticket {
              Text(ticket.dayKey).font(.caption).monospacedDigit()
              if let amount = session.state.waterMl {
                HStack(spacing: 4) { Text(amount, format: .number); Text("watch.ml") }
                  .font(.title2).monospacedDigit()
              }
              ForEach([250, 350, 500], id: \.self) { amount in
                Button { session.water(amount) } label: {
                  HStack { Image(systemName: "drop.fill"); Text(amount, format: .number); Text("watch.ml") }
                }
                .disabled(session.state.requiresDayRefresh || !ticket.contains(BILWearableDiaryWire.nowMs(now)))
                .accessibilityIdentifier("watch-water-\(amount)")
              }
              if !ticket.contains(BILWearableDiaryWire.nowMs(now)) { Text("watch.day_expired").font(.footnote) }
              Button("watch.refresh") { session.refresh() }
              if ticket.quickCalorieV == 1 {
                Button("watch.quick.title") { foodSelection = nil; calorieTicket = ticket; showCalories = true }
                  .disabled(session.state.requiresDayRefresh || !ticket.contains(BILWearableDiaryWire.nowMs(now)))
                  .accessibilityIdentifier("watch-quick-calories-open")
              }
            } else {
              Text("watch.pair_help").font(.footnote)
            }
            Text(BILWatchLabels.status(session.state.lastStatus))
              .font(.footnote).accessibilityIdentifier("watch-operation-status")
            if session.state.visiblePendingCount > 0 {
              HStack { Text("watch.pending"); Text(session.state.visiblePendingCount, format: .number) }.font(.caption)
              if session.reachable {
                Text("watch.phone_connected").font(.caption)
              } else {
                Text("watch.offline").font(.caption)
              }
              Button("watch.retry") { session.flush() }
            }
            Button("watch.pair") { session.pair() }
              .disabled(session.state.pending.contains { $0.type == "pair" })
              .accessibilityIdentifier("watch-pair")
          }
        }
        .padding(.horizontal, 4)
      }
      .onAppear { proxy.scrollTo(launchDestination.anchor, anchor: .top) }
      .onChange(of: launchTrigger) { _ in proxy.scrollTo(launchDestination.anchor, anchor: .top) }
    }
    .onReceive(tick) { date in now = date; session.flush() }
    .onChange(of: phase) { value in if value != .active { foodSelection = nil } }
    .onChange(of: session.familiarFoodGeneration) { _ in foodSelection = nil }
    .sheet(isPresented: $showCalories) {
      if let calorieTicket {
        NavigationStack { BILWatchQuickCaloriesView(session: session, ticket: calorieTicket) }
      }
    }
    .sheet(item: $foodSelection) { selection in
      NavigationStack { BILWatchFamiliarFoodView(session: session, selection: selection) }
    }
  }

  private var familiarFoodSection: some View {
    TimelineView(.periodic(from: Date(), by: 1)) { _ in
      if phase == .active, let foods = session.visibleFamiliarFoods(at: BILWearableDiaryWire.nowMs()) {
        VStack(alignment: .leading, spacing: 8) {
          Text("watch.food.title").font(.headline).accessibilityAddTraits(.isHeader)
          if foods.items.isEmpty { Text("watch.food.empty").font(.footnote) }
          ForEach(Array(foods.items.enumerated()), id: \.offset) { index, offer in
            Button {
              let now = BILWearableDiaryWire.nowMs()
              guard let current = session.visibleFamiliarFoods(at: now), current == foods,
                    let ticket = session.state.ticket else { return }
              showCalories = false
              foodSelection = BILWatchFoodSelection(ticket: ticket, offer: offer,
                expiresAtMs: foods.expiresAtMs, generation: session.familiarFoodGeneration)
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text(offer.name)
                Text(BILWatchFoodFormatting.portion(offer, locale: locale)).font(.caption)
              }
              .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("watch-familiar-food-\(index)")
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  private var nutritionSection: some View {
    TimelineView(.periodic(from: Date(), by: 1)) { _ in
      if phase == .active, let value = session.visibleNutrition(at: BILWearableDiaryWire.nowMs()) {
        VStack(alignment: .leading, spacing: 8) {
          if let remaining = value.remainingKcal {
            Text(String(format: NSLocalizedString("watch.nutrition.remaining_format", comment: "Remaining calories"),
                        remainingNumber(remaining)))
              .font(.headline).accessibilityIdentifier("watch-remaining-kcal")
          }
          if let carbs = value.carbsGrams { macro("watch.nutrition.carbs", carbs) }
          if let protein = value.proteinGrams { macro("watch.nutrition.protein", protein) }
          if let fat = value.fatGrams { macro("watch.nutrition.fat", fat) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("watch-live-nutrition")
      }
    }
  }

  private func macro(_ label: String, _ grams: Double) -> some View {
    let formatter = MeasurementFormatter()
    formatter.locale = locale
    formatter.unitStyle = .short
    formatter.unitOptions = .providedUnit
    formatter.numberFormatter.locale = locale
    formatter.numberFormatter.maximumFractionDigits = 1
    return VStack(alignment: .leading, spacing: 2) {
      Text(LocalizedStringKey(label)).font(.caption)
      Text(formatter.string(from: Measurement(value: grams, unit: UnitMass.grams)))
        .font(.body).monospacedDigit()
    }
    .accessibilityElement(children: .combine)
  }

  private func remainingNumber(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.locale = locale
    formatter.numberStyle = .decimal
    return formatter.string(from: NSNumber(value: value)) ?? String(value)
  }
}

private struct BILWatchQuickCaloriesView: View {
  @ObservedObject var session: BILWatchSession
  let ticket: BILWearableDiaryTicket
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var phase
  @Environment(\.locale) private var locale
  @State private var amountKcal = 250
  @State private var mealType = "snack"
  @State private var review: BILWearableDiaryCalorieReview?
  @State private var confirming = false
  @State private var submitting = false
  @State private var failed = false

  var body: some View {
    Form {
      VStack(alignment: .leading, spacing: 4) {
        Text("watch.quick.calories")
          .font(.caption)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityHidden(true)
        Stepper(value: $amountKcal, in: 1...10000, step: 1) {
          Text(amountKcal, format: .number.locale(locale))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        }
        .accessibilityLabel(Text("watch.quick.calories"))
        .accessibilityValue(Text(energy(amountKcal)))
        .accessibilityIdentifier("watch-quick-calories-amount")
      }
      Picker("watch.quick.meal", selection: $mealType) {
        ForEach(["breakfast", "lunch", "dinner", "snack"], id: \.self) { meal in
          Text(BILWatchLabels.meal(meal)).tag(meal)
        }
      }
      .accessibilityIdentifier("watch-quick-calories-meal")
      Text(ticket.dayKey).font(.caption).monospacedDigit()
      Text("watch.quick.calories_only").font(.footnote)
      if failed {
        if !session.storageReady { Text("watch.storage_unavailable").font(.footnote) }
        else if session.state.lastStatus == "queue_full" { Text("watch.status.queue_full").font(.footnote) }
        else { Text("watch.status.quick_calories_review_required").font(.footnote) }
      }
      Button("watch.quick.review") {
        review = try? BILWearableDiaryCalorieReview(ticket: ticket, amountKcal: amountKcal, mealType: mealType)
        confirming = review != nil
        failed = review == nil
      }
      .disabled(!canReview || submitting)
      .accessibilityIdentifier("watch-quick-calories-review")
      Button("watch.quick.cancel", role: .cancel) { dismiss() }
    }
    .navigationTitle("watch.quick.title")
    .alert("watch.quick.review", isPresented: $confirming, presenting: review) { confirmed in
      Button("watch.quick.confirm") {
        guard !submitting else { return }
        submitting = true
        if session.calories(confirmed) { dismiss() }
        else { failed = true; submitting = false }
        review = nil
      }
      Button("watch.quick.cancel", role: .cancel) { review = nil }
    } message: { confirmed in
      Text(energy(confirmed.amountKcal)) + Text("\n") +
        Text(BILWatchLabels.meal(confirmed.mealType)) +
        Text("\n\(confirmed.ticket.dayKey)\n") + Text("watch.quick.calories_only")
    }
    .onChange(of: phase) { value in
      if value != .active { confirming = false; review = nil; dismiss() }
    }
    .onChange(of: session.state.ticket) { value in
      if value != ticket { confirming = false; review = nil; failed = true }
    }
  }

  private var canReview: Bool {
    phase == .active && session.storageReady && session.state.ticket == ticket &&
      !session.state.requiresDayRefresh && ticket.quickCalorieV == 1 &&
      ticket.contains(BILWearableDiaryWire.nowMs())
  }

  private func energy(_ value: Int) -> String {
    let formatter = MeasurementFormatter()
    formatter.locale = locale
    formatter.unitStyle = .short
    formatter.unitOptions = .providedUnit
    formatter.numberFormatter.locale = locale
    formatter.numberFormatter.maximumFractionDigits = 0
    return formatter.string(from: Measurement(value: Double(value), unit: UnitEnergy.kilocalories))
  }
}

private enum BILWatchLabels {
  static func status(_ status: String) -> String {
    switch status {
    case "not_paired": return localized("watch.status.not_paired", "Pairing required")
    case "pair_pending": return localized("watch.status.pair_pending", "Pair request queued")
    case "pending": return localized("watch.status.pending", "Waiting for confirmation")
    case "ready": return localized("watch.status.ready", "Ready")
    case "stored": return localized("watch.status.stored", "Water saved on iPhone")
    case "rejected": return localized("watch.status.rejected", "Request declined. Open BIL on iPhone to review pairing.")
    case "retry": return localized("watch.status.retry", "Not confirmed. Retry keeps the same entry.")
    case "queue_full": return localized("watch.status.queue_full", "Queue full. Connect iPhone to finish pending entries.")
    case "refresh_required": return localized("watch.status.refresh_required", "Refresh the day before adding water.")
    case "diary_closed": return localized("watch.status.diary_closed", "Diary closed. Open BIL on iPhone to review.")
    case "pairing_window_closed":
      return localized("watch.status.pairing_window_closed", "Pairing window closed. Open it in BIL on iPhone, then pair again.")
    case "calories_stored": return localized("watch.status.calories_stored", "Calories saved on iPhone")
    case "quick_calories_review_required":
      return localized("watch.status.quick_calories_review_required", "Day or pairing changed. Refresh and review again.")
    case "food_stored": return localized("watch.status.food_stored", "Added to diary")
    case "food_changed": return localized("watch.status.food_changed", "Refresh foods and review this portion again.")
    default: return localized("watch.status.review_on_phone", "Entry declined. Open BIL on iPhone to review.")
    }
  }

  static func meal(_ meal: String) -> String {
    switch meal {
    case "breakfast": return localized("watch.quick.breakfast", "Breakfast")
    case "lunch": return localized("watch.quick.lunch", "Lunch")
    case "dinner": return localized("watch.quick.dinner", "Dinner")
    case "snack": return localized("watch.quick.snack", "Snack")
    default: return localized("watch.quick.meal", "Meal type")
    }
  }

  private static func localized(_ key: String, _ fallback: String) -> String {
    Bundle.main.localizedString(forKey: key, value: fallback, table: nil)
  }
}

// All selected names/portions are ephemeral UI state. Invalidation clears the
// presentation and sheet; only the opaque offer ticket reaches the disk queue.
private struct BILWatchFoodSelection: Identifiable {
  let id = UUID()
  let ticket: BILWearableDiaryTicket
  let offer: BILWearableDiaryFoodOffer
  let expiresAtMs: Int64
  let generation: UUID
}

private enum BILWatchFoodFormatting {
  static func portion(_ offer: BILWearableDiaryFoodOffer, locale: Locale) -> String {
    let amount = offer.quantity.formatted(.number.precision(.significantDigits(1...17)).locale(locale))
    return "\(amount) \(offer.unit)"
  }

  static func energy(_ value: Double, locale: Locale) -> String {
    let formatter = MeasurementFormatter()
    formatter.locale = locale
    formatter.unitStyle = .short
    formatter.unitOptions = .providedUnit
    formatter.numberFormatter.locale = locale
    formatter.numberFormatter.usesSignificantDigits = true
    formatter.numberFormatter.maximumSignificantDigits = 17
    return formatter.string(from: Measurement(value: value, unit: UnitEnergy.kilocalories))
  }
}

private struct BILWatchFamiliarFoodView: View {
  @ObservedObject var session: BILWatchSession
  let selection: BILWatchFoodSelection
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var phase
  @Environment(\.locale) private var locale
  @State private var mealType = "snack"
  @State private var review: BILWearableDiaryFoodReview?
  @State private var confirming = false
  @State private var submitting = false
  @State private var failed = false

  var body: some View {
    Form {
      if current {
        Text(selection.offer.name).font(.headline)
        Text(BILWatchFoodFormatting.portion(selection.offer, locale: locale)).monospacedDigit()
          .accessibilityIdentifier("watch-food-confirmed-portion")
        if let calories = selection.offer.caloriesKcal {
          Text(BILWatchFoodFormatting.energy(calories, locale: locale)).font(.footnote)
        }
        Picker("watch.quick.meal", selection: $mealType) {
          ForEach(["breakfast", "lunch", "dinner", "snack"], id: \.self) { meal in
            Text(BILWatchLabels.meal(meal)).tag(meal)
          }
        }
        Text(selection.ticket.dayKey).font(.caption).monospacedDigit()
        if failed {
          Text(BILWatchLabels.status(session.state.lastStatus == "queue_full" ? "queue_full" : "food_changed"))
        }
        Button("watch.quick.review") {
          guard current else { failed = true; return }
          review = try? BILWearableDiaryFoodReview(ticket: selection.ticket, offer: selection.offer,
            expiresAtMs: selection.expiresAtMs, mealType: mealType)
          confirming = review != nil
          failed = review == nil
        }
        .disabled(submitting)
      } else {
        Text("watch.status.food_changed")
      }
      Button("watch.quick.cancel", role: .cancel) { dismiss() }
    }
    .navigationTitle("watch.food.title")
    .alert("watch.quick.review", isPresented: $confirming, presenting: review) { confirmed in
      Button("watch.quick.confirm") {
        guard !submitting else { return }
        submitting = true
        if session.food(confirmed, generation: selection.generation) { dismiss() }
        else { failed = true; submitting = false }
        review = nil
      }
      Button("watch.quick.cancel", role: .cancel) { review = nil }
    } message: { confirmed in
      Text(confirmed.offer.name) + Text("\n\(BILWatchFoodFormatting.portion(confirmed.offer, locale: locale))\n") +
        Text(BILWatchLabels.meal(confirmed.mealType)) + Text("\n\(confirmed.ticket.dayKey)")
    }
    .onChange(of: phase) { value in if value != .active { confirming = false; review = nil; dismiss() } }
    .onChange(of: session.familiarFoodGeneration) { _ in confirming = false; review = nil; dismiss() }
  }

  private var current: Bool {
    guard phase == .active, session.storageReady, session.state.ticket == selection.ticket,
          session.familiarFoodGeneration == selection.generation,
          let foods = session.visibleFamiliarFoods(at: BILWearableDiaryWire.nowMs()) else { return false }
    return foods.expiresAtMs == selection.expiresAtMs && foods.items.contains(selection.offer)
  }
}
