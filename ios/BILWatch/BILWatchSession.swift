import Combine
import Foundation
import WatchConnectivity

final class BILWatchSession: NSObject, ObservableObject, WCSessionDelegate {
  @Published private(set) var state = BILWearableDiaryWatchQueue(watchId: UUID().uuidString.lowercased())
  @Published private(set) var storageReady = false
  @Published private(set) var reachable = false
  @Published private(set) var liveNutrition = BILWearableDiaryLiveNutrition()
  @Published private(set) var liveFamiliarFoods = BILWearableDiaryLiveFamiliarFoods()
  @Published private(set) var familiarFoodGeneration = UUID()
  private var foreground = false
  private var nutritionExpiry: Timer?
  private var familiarFoodExpiry: Timer?
  private let session: WCSession? = WCSession.isSupported() ? .default : nil
  private var store: BILWearableDiaryStore<BILWearableDiaryWatchQueue>?

  override init() {
    super.init()
    restore()
    session?.delegate = self
    session?.activate()
  }

  private func restore() {
    clearNutrition()
    clearFamiliarFoods()
    do {
      let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
      let disk = try BILWearableDiaryStore<BILWearableDiaryWatchQueue>(
        directory: support.appendingPathComponent("BILWearableDiary", isDirectory: true), name: "watch-v1.json")
      let restored = try disk.load(or: BILWearableDiaryWatchQueue(watchId: UUID().uuidString.lowercased()))
      guard BILWearableDiaryWire.uuid(restored.watchId),
            restored.pending.count <= BILWearableDiaryWire.maximumPending,
            restored.acceptedResponseIds.count <= 256,
            restored.acceptedResponseIds.allSatisfy(BILWearableDiaryWire.uuid) else { throw BILWearableDiaryError.storage }
      for request in restored.pending {
        try request.validate()
        guard request.watchId == restored.watchId else { throw BILWearableDiaryError.storage }
      }
      if let capability = restored.ticket?.quickCalorieV, capability != 1 { throw BILWearableDiaryError.storage }
      if let refreshId = restored.waterSummaryRefreshId {
        guard restored.pending.contains(where: {
          $0.id == refreshId && $0.type == "refresh" && $0.nutritionV == nil && $0.familiarFoodV == nil
        }) else { throw BILWearableDiaryError.storage }
      }
      try disk.save(restored)
      store = disk
      state = restored
      storageReady = true
    } catch { storageReady = false }
  }

  func resume() {
    expireNutrition()
    expireFamiliarFoods()
    if !storageReady { restore() }
    flush()
  }

  func foregroundChanged(_ active: Bool) {
    foreground = active
    if !active { clearFamiliarFoods() }
    if active { resume() } else { clearNutrition() }
  }

  func visibleNutrition(at instant: Int64) -> BILWearableDiaryNutrition? {
    liveNutrition.visible(ticket: state.ticket, requiresDayRefresh: state.requiresDayRefresh,
                          foreground: foreground && storageReady, at: instant)
  }

  func visibleFamiliarFoods(at instant: Int64) -> BILWearableDiaryFamiliarFoods? {
    liveFamiliarFoods.visible(ticket: state.ticket, requiresDayRefresh: state.requiresDayRefresh,
                             foreground: foreground && storageReady, at: instant)
  }

  private func clearFamiliarFoods() {
    familiarFoodExpiry?.invalidate()
    familiarFoodExpiry = nil
    if !liveFamiliarFoods.isEmpty {
      liveFamiliarFoods.clear()
      familiarFoodGeneration = UUID()
    }
  }

  private func expireFamiliarFoods() {
    if visibleFamiliarFoods(at: BILWearableDiaryWire.nowMs()) == nil { clearFamiliarFoods() }
  }

  private func scheduleFamiliarFoodExpiry() {
    familiarFoodExpiry?.invalidate()
    familiarFoodExpiry = nil
    let now = BILWearableDiaryWire.nowMs()
    guard let value = visibleFamiliarFoods(at: now) else { clearFamiliarFoods(); return }
    let timer = Timer(timeInterval: max(0.001, Double(value.expiresAtMs - now) / 1000), repeats: false) { [weak self] _ in
      self?.clearFamiliarFoods()
    }
    familiarFoodExpiry = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func clearNutrition() {
    nutritionExpiry?.invalidate()
    nutritionExpiry = nil
    if !liveNutrition.isEmpty { liveNutrition.clear() }
  }

  private func expireNutrition() {
    if visibleNutrition(at: BILWearableDiaryWire.nowMs()) == nil { clearNutrition() }
  }

  private func scheduleNutritionExpiry() {
    nutritionExpiry?.invalidate()
    nutritionExpiry = nil
    let now = BILWearableDiaryWire.nowMs()
    guard let value = visibleNutrition(at: now) else { clearNutrition(); return }
    let timer = Timer(timeInterval: max(0.001, Double(value.expiresAtMs - now) / 1000), repeats: false) { [weak self] _ in
      self?.clearNutrition()
    }
    nutritionExpiry = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  @MainActor
  func receiveBackgroundTransfers() async {
    resume()
    let deadline = ProcessInfo.processInfo.systemUptime + 20
    while !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline {
      guard let session else { return }
      // Yield the main queue so incoming delegate work can save its receipt.
      do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return }
      if session.activationState == .activated && !session.hasContentPending { return }
    }
    // Expiration never confirms/removes a request: stable local captures retry.
  }

  func pair() { clearNutrition(); clearFamiliarFoods(); _ = update { try $0.pair(at: BILWearableDiaryWire.nowMs()) } }
  func refresh() { clearNutrition(); clearFamiliarFoods(); _ = update { try $0.refresh(at: BILWearableDiaryWire.nowMs()) } }
  func water(_ amount: Int) { _ = update { try $0.water(amount, at: BILWearableDiaryWire.nowMs()) } }

  func calories(_ review: BILWearableDiaryCalorieReview) -> Bool {
    guard foreground, storageReady, state.ticket == review.ticket else {
      var next = state
      next.lastStatus = "quick_calories_review_required"
      state = next
      return false
    }
    clearFamiliarFoods()
    clearNutrition() // No stale remaining/macros while a calorie-only write waits.
    let queued = update { try $0.calories(review, at: BILWearableDiaryWire.nowMs()) }
    if !queued, state.lastStatus == "refresh_required" {
      var next = state
      next.lastStatus = "quick_calories_review_required"
      state = next
    }
    return queued
  }

  func food(_ review: BILWearableDiaryFoodReview, generation: UUID) -> Bool {
    let now = BILWearableDiaryWire.nowMs()
    guard foreground, storageReady, state.ticket == review.ticket,
          generation == familiarFoodGeneration, let foods = visibleFamiliarFoods(at: now),
          foods.expiresAtMs == review.expiresAtMs, foods.items.contains(review.offer) else {
      var next = state
      next.lastStatus = "food_changed"
      state = next
      clearFamiliarFoods()
      return false
    }
    clearNutrition()
    let queued = update { try $0.food(review, at: now) }
    if queued { clearFamiliarFoods() }
    else if state.lastStatus == "refresh_required" {
      var next = state
      next.lastStatus = "food_changed"
      state = next
      clearFamiliarFoods()
    }
    return queued
  }

  @discardableResult
  private func update(_ action: (inout BILWearableDiaryWatchQueue) throws -> Void) -> Bool {
    expireNutrition()
    expireFamiliarFoods()
    guard storageReady, let store else { return false }
    do {
      var next = state
      try action(&next)
      try store.save(next) // Stable operation ID and capture persist before any send.
      state = next
      flush()
      return true
    } catch BILWearableDiaryError.full {
      var next = state
      next.lastStatus = "queue_full"
      state = next
    } catch BILWearableDiaryError.invalid {
      var next = state
      next.lastStatus = "refresh_required"
      state = next
    } catch { storageReady = false; clearNutrition(); clearFamiliarFoods() }
    return false
  }

  func flush() {
    expireNutrition()
    expireFamiliarFoods()
    guard storageReady, let session, session.activationState == .activated,
          session.isCompanionAppInstalled else { reachable = false; clearNutrition(); clearFamiliarFoods(); return }
    reachable = session.isReachable
    if foreground, reachable, state.waterSummaryNeedsRefresh == true {
      guard let store else { return }
      do {
        var next = state
        if try next.refreshWaterSummary(at: BILWearableDiaryWire.nowMs()) {
          try store.save(next)
          state = next
        }
      } catch {
        storageReady = false
        clearNutrition()
        clearFamiliarFoods()
        return
      }
    }
    if !reachable { clearNutrition() }
    if !reachable { clearFamiliarFoods() }
    for request in state.pending {
      guard let body = try? BILWearableDiaryWire.encode(request) else { continue }
      if session.outstandingUserInfoTransfers.contains(where: {
        $0.userInfo[BILWearableDiaryWire.key] as? String == body
      }) { continue }
      let message: [String: Any] = [BILWearableDiaryWire.key: body]
      session.transferUserInfo(message)
      if session.isReachable {
        session.sendMessage(message, replyHandler: { _ in }, errorHandler: { _ in })
      }
    }
  }

  private func receive(_ message: [String: Any], allowSnapshot: Bool = false) -> Bool {
    expireNutrition()
    expireFamiliarFoods()
    guard let body = message[BILWearableDiaryWire.key] as? String,
          let response = try? BILWearableDiaryWire.response(body),
          response.isDurableReceipt || allowSnapshot, storageReady, let store else { return false }
    do {
      let pending = state.pending.first { $0.id == response.id }
      let isWaterSummaryRefresh = pending.map { $0.id == state.waterSummaryRefreshId } ?? false
      if isWaterSummaryRefresh, response.status == "ready", !foreground { return false }
      var next = state
      guard try next.receive(body) else { return false }
      try store.save(next)
      state = next
      if !isWaterSummaryRefresh && ["paired", "ready"].contains(response.status) {
        liveNutrition.replace(from: response, ticket: state.ticket, wasPending: pending != nil,
                              foreground: foreground, at: BILWearableDiaryWire.nowMs())
        scheduleNutritionExpiry()
        if pending != nil {
          liveFamiliarFoods.replace(from: response, ticket: state.ticket, wasPending: true,
                                    foreground: foreground, at: BILWearableDiaryWire.nowMs())
          familiarFoodGeneration = UUID()
          scheduleFamiliarFoodExpiry()
        }
      } else if let pending, ["rejected", "retry"].contains(response.status),
                pending.type == "pair" || pending.epoch == state.ticket?.epoch {
        clearNutrition()
        clearFamiliarFoods()
      }
      if pending?.type == "food", response.status == "stored" { clearNutrition(); clearFamiliarFoods() }
      expireNutrition()
      expireFamiliarFoods()
    } catch { return false }
    flush()
    // Stop any redundant durable retry only after the terminal state was saved.
    guard let session else { return true }
    let live = Set(state.pending.map(\.id))
    for transfer in session.outstandingUserInfoTransfers {
      guard let body = transfer.userInfo[BILWearableDiaryWire.key] as? String,
            let request = try? BILWearableDiaryWire.request(body), !live.contains(request.id) else { continue }
      transfer.cancel()
    }
    return true
  }

  func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
               error: Error?) {
    DispatchQueue.main.async { [weak self] in if error == nil { self?.flush() } }
  }

  func sessionReachabilityDidChange(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in self?.flush() }
  }

  func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
    DispatchQueue.main.async { [weak self] in self?.flush() }
  }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    DispatchQueue.main.async { [weak self] in _ = self?.receive(userInfo) }
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    DispatchQueue.main.async { [weak self] in _ = self?.receive(message) }
  }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any],
               replyHandler: @escaping ([String: Any]) -> Void) {
    DispatchQueue.main.async { [weak self] in
      replyHandler(["accepted": self?.receive(message, allowSnapshot: true) ?? false])
    }
  }

  func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
    // Transport delivery is not a diary commit. Keep the local request until
    // its matching phone response; foreground resume/Retry retries the same ID.
    DispatchQueue.main.async { [weak self] in self?.reachable = session.isReachable }
  }
}
