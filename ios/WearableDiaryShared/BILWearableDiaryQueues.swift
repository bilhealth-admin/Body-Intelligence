import Foundation

struct BILWearableDiaryPhoneMailbox: Codable {
  let peer: String
  var inbox: [BILWearableDiaryEnvelope] = []
  var replies: [BILWearableDiaryEnvelope] = []

  mutating func receive(_ body: String) throws {
    let request = try BILWearableDiaryWire.request(body)
    if let old = inbox.first(where: { $0.id == request.id }) {
      guard old.watchId == request.watchId, old.body == body else { throw BILWearableDiaryError.changed }
      return
    }
    guard inbox.count < BILWearableDiaryWire.maximumPending else { throw BILWearableDiaryError.full }
    inbox.append(BILWearableDiaryEnvelope(id: request.id, watchId: request.watchId, body: body))
  }

  mutating func reply(_ body: String) throws {
    let response = try BILWearableDiaryWire.response(body)
    guard response.isDurableReceipt else { throw BILWearableDiaryError.invalid }
    guard inbox.contains(where: { $0.id == response.id && $0.watchId == response.watchId }) else {
      throw BILWearableDiaryError.invalid
    }
    if let index = replies.firstIndex(where: { $0.id == response.id }) {
      replies[index] = BILWearableDiaryEnvelope(id: response.id, watchId: response.watchId, body: body)
    } else {
      guard replies.count < BILWearableDiaryWire.maximumPending else { throw BILWearableDiaryError.full }
      replies.append(BILWearableDiaryEnvelope(id: response.id, watchId: response.watchId, body: body))
    }
  }

  mutating func acknowledge(_ id: String) {
    inbox.removeAll { $0.id == id }
  }
}

struct BILWearableDiaryWatchQueue: Codable {
  let watchId: String
  var ticket: BILWearableDiaryTicket?
  var requiresDayRefresh = false
  var waterMl: Int?
  var pending: [BILWearableDiaryRequest] = []
  var acceptedResponseIds: [String] = []
  var lastStatus = "not_paired"
  // Optional so queues persisted by previous Watch versions remain readable.
  var waterSummaryNeedsRefresh: Bool?
  var waterSummaryRefreshId: String?

  var visiblePendingCount: Int {
    pending.filter { $0.id != waterSummaryRefreshId }.count
  }

  mutating func pair(at instant: Int64) throws {
    if pending.contains(where: { $0.type == "pair" }) { return }
    try append(BILWearableDiaryRequest(type: "pair", id: UUID().uuidString.lowercased(),
                                     watchId: watchId, occurredAtMs: instant, nutritionV: 1, quickCalorieV: 1, familiarFoodV: 1))
    lastStatus = "pair_pending"
  }

  mutating func refresh(at instant: Int64) throws {
    guard let ticket else { throw BILWearableDiaryError.invalid }
    if pending.contains(where: { $0.type == "refresh" }) { return }
    try append(BILWearableDiaryRequest(type: "refresh", id: UUID().uuidString.lowercased(),
                                     watchId: watchId, epoch: ticket.epoch, occurredAtMs: instant, nutritionV: 1, quickCalorieV: 1, familiarFoodV: 1))
    lastStatus = "pending"
  }

  // This is a read-only refresh. The phone still authorizes the active owner
  // and returns its current total on the live connection.
  mutating func refreshWaterSummary(at instant: Int64) throws -> Bool {
    guard waterSummaryNeedsRefresh == true, let ticket, !requiresDayRefresh,
          ticket.contains(instant), pending.count < BILWearableDiaryWire.maximumPending,
          !pending.contains(where: { request in
            request.type == "pair" || request.type == "refresh" ||
              (request.type == "water" && request.epoch == ticket.epoch && request.dayKey == ticket.dayKey)
          }) else { return false }

    let request = BILWearableDiaryRequest(type: "refresh", id: UUID().uuidString.lowercased(),
      watchId: watchId, epoch: ticket.epoch, occurredAtMs: instant, quickCalorieV: ticket.quickCalorieV)
    try append(request)
    waterSummaryNeedsRefresh = nil
    waterSummaryRefreshId = request.id
    return true
  }

  mutating func water(_ amount: Int, at instant: Int64) throws {
    guard let ticket, !requiresDayRefresh, ticket.contains(instant) else { throw BILWearableDiaryError.invalid }
    try append(BILWearableDiaryRequest(type: "water", id: UUID().uuidString.lowercased(),
                                     watchId: watchId, epoch: ticket.epoch, dayKey: ticket.dayKey,
                                     dayTicket: ticket.dayTicket, occurredAtMs: instant, amountMl: amount))
    lastStatus = "pending"
  }

  mutating func calories(_ review: BILWearableDiaryCalorieReview, at instant: Int64) throws {
    guard let ticket, ticket == review.ticket, ticket.quickCalorieV == 1,
          !requiresDayRefresh, ticket.contains(instant) else { throw BILWearableDiaryError.invalid }
    try append(BILWearableDiaryRequest(type: "calories", id: UUID().uuidString.lowercased(),
      watchId: watchId, epoch: ticket.epoch, dayKey: ticket.dayKey, dayTicket: ticket.dayTicket,
      occurredAtMs: instant, amountKcal: review.amountKcal, mealType: review.mealType))
    lastStatus = "pending"
  }

  mutating func food(_ review: BILWearableDiaryFoodReview, at instant: Int64) throws {
    guard let ticket, ticket == review.ticket, !requiresDayRefresh, ticket.contains(instant),
          instant < review.expiresAtMs else { throw BILWearableDiaryError.invalid }
    try append(BILWearableDiaryRequest(type: "food", id: UUID().uuidString.lowercased(), watchId: watchId,
      epoch: ticket.epoch, dayKey: ticket.dayKey, dayTicket: ticket.dayTicket, occurredAtMs: instant,
      mealType: review.mealType, offerTicket: review.offer.offerTicket))
    lastStatus = "pending"
  }

  private mutating func append(_ request: BILWearableDiaryRequest) throws {
    try request.validate()
    guard pending.count < BILWearableDiaryWire.maximumPending else { throw BILWearableDiaryError.full }
    pending.append(request)
  }

  // Unknown, cross-install and already-consumed replies cannot reset a newer
  // ticket. A queued old-day water request keeps its original signed ticket.
  @discardableResult
  mutating func receive(_ body: String) throws -> Bool {
    let response = try BILWearableDiaryWire.response(body)
    guard response.watchId == watchId else { return false }
    guard let request = pending.first(where: { $0.id == response.id }) else {
      // Value-free consumed IDs permit a lost immediate acceptance reply to be
      // retried without applying an old snapshot over a newer ticket.
      return acceptedResponseIds.contains(response.id)
    }
    if response.nutrition != nil, request.nutritionV != 1 { throw BILWearableDiaryError.invalid }
    if response.quickCalorieV != nil, request.quickCalorieV != 1 { throw BILWearableDiaryError.invalid }
    if response.familiarFoods != nil, request.familiarFoodV != 1 { throw BILWearableDiaryError.invalid }
    let isWaterSummaryRefresh = request.id == waterSummaryRefreshId
    if response.status == "retry" {
      if !isWaterSummaryRefresh { lastStatus = "retry" }
      return true
    }
    switch (request.type, response.status) {
    case ("refresh", "ready") where isWaterSummaryRefresh && request.epoch != ticket?.epoch:
      // Consume a late response without replacing a newer pairing.
      break
    case ("refresh", "rejected") where isWaterSummaryRefresh && request.epoch != ticket?.epoch:
      break
    case ("pair", "paired"), ("refresh", "ready"):
      let next = try response.ticket()
      if isWaterSummaryRefresh, next.epoch != request.epoch { throw BILWearableDiaryError.invalid }
      let changedDay = ticket?.dayKey != next.dayKey || ticket?.epoch != next.epoch
      if changedDay {
        waterMl = nil
        waterSummaryNeedsRefresh = nil
      }
      ticket = next
      requiresDayRefresh = false
      waterMl = response.waterMl ?? waterMl
      if !isWaterSummaryRefresh || changedDay { lastStatus = "ready" }
    case ("water", "stored"):
      // A commit receipt never contains the total. Schedule a scoped live read
      // only for the currently displayed ticket.
      if let ticket, request.epoch == ticket.epoch, request.dayKey == ticket.dayKey,
         request.dayTicket == ticket.dayTicket {
        waterSummaryNeedsRefresh = true
      }
      lastStatus = "stored"
    case ("calories", "stored"):
      // Amount/meal are committed on phone; receipt cannot invent macro totals.
      lastStatus = "calories_stored"
    case ("food", "stored"): lastStatus = "food_stored"
    case (_, "rejected"):
      // Only matching retired authorization clears pairing. Day/clock/owner
      // problems must not silently turn an old operation into a new-day write.
      switch response.reason {
      case "pairing_required":
        if request.epoch == ticket?.epoch {
          ticket = nil
          waterMl = nil
          waterSummaryNeedsRefresh = nil
        }
        lastStatus = "not_paired"
      case "invalid_ticket", "diary_closed":
        if request.epoch == ticket?.epoch { requiresDayRefresh = true }
        lastStatus = response.reason == "diary_closed" ? "diary_closed" : "refresh_required"
      case "pairing_window_closed": lastStatus = "pairing_window_closed"
      case "food_changed": lastStatus = "food_changed"
      case "operation_conflict", "request_from_future", "owner_unavailable": lastStatus = "review_on_phone"
      default: lastStatus = "rejected"
      }
    default: throw BILWearableDiaryError.invalid
    }
    if isWaterSummaryRefresh { waterSummaryRefreshId = nil }
    pending.removeAll { $0.id == response.id }
    acceptedResponseIds.append(response.id)
    if acceptedResponseIds.count > 256 { acceptedResponseIds.removeFirst(acceptedResponseIds.count - 256) }
    return true
  }
}

// Editable controls create only this immutable review. The request ID and true
// event instant are created only after the user confirms, against this ticket.
struct BILWearableDiaryCalorieReview: Equatable {
  let ticket: BILWearableDiaryTicket
  let amountKcal: Int
  let mealType: String

  init(ticket: BILWearableDiaryTicket, amountKcal: Int, mealType: String) throws {
    guard ticket.quickCalorieV == 1, (1...10000).contains(amountKcal),
          ["breakfast", "lunch", "dinner", "snack"].contains(mealType) else { throw BILWearableDiaryError.invalid }
    self.ticket = ticket
    self.amountKcal = amountKcal
    self.mealType = mealType
  }
}

// UI-only review. The disk queue copies only its opaque ticket and meal choice.
struct BILWearableDiaryFoodReview: Equatable {
  let ticket: BILWearableDiaryTicket
  let offer: BILWearableDiaryFoodOffer
  let expiresAtMs: Int64
  let mealType: String

  init(ticket: BILWearableDiaryTicket, offer: BILWearableDiaryFoodOffer, expiresAtMs: Int64, mealType: String) throws {
    try offer.validate()
    guard expiresAtMs > 0, expiresAtMs <= ticket.dayEndsAtMs,
          ["breakfast", "lunch", "dinner", "snack"].contains(mealType) else { throw BILWearableDiaryError.invalid }
    self.ticket = ticket
    self.offer = offer
    self.expiresAtMs = expiresAtMs
    self.mealType = mealType
  }
}
