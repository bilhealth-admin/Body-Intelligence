import XCTest
@testable import Runner

final class BILWearableDiaryTests: XCTestCase {
  private let watchId = "11111111-1111-4111-8111-111111111111"
  private let epoch = String(repeating: "a", count: 32)
  private let nextEpoch = String(repeating: "b", count: 32)
  private let start: Int64 = 1_793_505_600_000 // 2026-11-01T04:00Z
  private let end: Int64 = 1_793_595_600_000   // 25 hours; no local-day arithmetic

  private func paired(_ queue: inout BILWearableDiaryWatchQueue, day: String = "2026-11-01",
                      epoch: String? = nil, quickCalorieV: Int? = nil,
                      familiarFoods: BILWearableDiaryFamiliarFoods? = nil) throws {
    try queue.pair(at: start)
    let pair = try XCTUnwrap(queue.pending.first { $0.type == "pair" })
    let response = BILWearableDiaryResponse(id: pair.id, watchId: watchId, status: "paired",
      epoch: epoch ?? self.epoch, dayKey: day, dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, waterMl: 0, quickCalorieV: quickCalorieV, familiarFoods: familiarFoods)
    try queue.receive(BILWearableDiaryWire.encode(response))
  }

  func testPairHasActualInstantAndLowercaseStableInstallIdentity() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try queue.pair(at: start + 123)
    let request = try XCTUnwrap(queue.pending.first)
    XCTAssertEqual(request.occurredAtMs, start + 123)
    XCTAssertEqual(request.watchId, watchId)
    XCTAssertEqual(request.id, request.id.lowercased())
    let restored = try JSONDecoder().decode(BILWearableDiaryWatchQueue.self, from: JSONEncoder().encode(queue))
    XCTAssertEqual(restored.watchId, watchId)
    XCTAssertEqual(restored.pending, queue.pending)
    try queue.pair(at: start + 999)
    XCTAssertEqual(queue.pending, restored.pending, "Retry must not create another pair ID")
  }

  func testOfflineWaterPreservesTicketInstantDayAndOperationAcrossRestore() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    XCTAssertEqual(queue.waterMl, 0)
    try queue.water(350, at: end - 1)
    let capture = try XCTUnwrap(queue.pending.first)
    let restored = try JSONDecoder().decode(BILWearableDiaryWatchQueue.self, from: JSONEncoder().encode(queue))
    XCTAssertEqual(restored.pending.first, capture)
    XCTAssertEqual(capture.dayKey, "2026-11-01")
    XCTAssertEqual(capture.dayTicket, "opaque-signed-day-ticket")
    XCTAssertEqual(capture.occurredAtMs, end - 1)
    XCTAssertEqual(capture.amountMl, 350)
    XCTAssertThrowsError(try queue.water(250, at: end))
    XCTAssertThrowsError(try queue.water(250, at: start - 1))
    XCTAssertThrowsError(try queue.water(251, at: start))
    XCTAssertEqual(queue.pending.count, 1)
  }

  func testRetryRetainsCaptureAndOnlyMatchingTerminalReceiptRemovesIt() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    try queue.water(250, at: start + 1)
    let request = try XCTUnwrap(queue.pending.first)
    let retry = BILWearableDiaryResponse(id: request.id, watchId: watchId, status: "retry")
    try queue.receive(BILWearableDiaryWire.encode(retry))
    XCTAssertEqual(queue.pending, [request])
    let other = BILWearableDiaryResponse(id: request.id,
      watchId: "22222222-2222-4222-8222-222222222222", status: "stored")
    try queue.receive(BILWearableDiaryWire.encode(other))
    XCTAssertEqual(queue.pending, [request])
    let stored = BILWearableDiaryResponse(id: request.id, watchId: watchId, status: "stored")
    try queue.receive(BILWearableDiaryWire.encode(stored))
    XCTAssertTrue(queue.pending.isEmpty)
    XCTAssertEqual(queue.waterMl, 0, "Value-free commit must not invent a new total; live Refresh supplies it")
    XCTAssertTrue(try queue.receive(BILWearableDiaryWire.encode(stored)), "Lost acceptance replies can retry without resetting state")
  }

  func testStoredWaterRefreshUsesPhoneTotalAndWaitsForExistingRefresh() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue, quickCalorieV: 1)
    try queue.water(350, at: start + 1)
    let water = try XCTUnwrap(queue.pending.first)
    try queue.refresh(at: start + 2)
    let earlierRefresh = try XCTUnwrap(queue.pending.last)
    let stored = BILWearableDiaryResponse(id: water.id, watchId: watchId, status: "stored")
    try queue.receive(BILWearableDiaryWire.encode(stored))
    XCTAssertEqual(queue.waterMl, 0)
    XCTAssertEqual(queue.lastStatus, "stored")
    XCTAssertFalse(try queue.refreshWaterSummary(at: start + 3))

    let stale = BILWearableDiaryResponse(id: earlierRefresh.id, watchId: watchId, status: "ready",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, waterMl: 100, quickCalorieV: 1)
    try queue.receive(BILWearableDiaryWire.encode(stale))
    XCTAssertTrue(try queue.refreshWaterSummary(at: start + 4))
    let read = try XCTUnwrap(queue.pending.first)
    XCTAssertEqual(read.type, "refresh")
    XCTAssertEqual(read.epoch, epoch)
    XCTAssertEqual(read.quickCalorieV, 1)
    XCTAssertNil(read.amountMl)
    XCTAssertNil(read.nutritionV)
    XCTAssertNil(read.familiarFoodV)
    XCTAssertEqual(queue.visiblePendingCount, 0)
    queue = try JSONDecoder().decode(BILWearableDiaryWatchQueue.self, from: JSONEncoder().encode(queue))
    XCTAssertEqual(queue.waterSummaryRefreshId, read.id)

    let retry = BILWearableDiaryResponse(id: read.id, watchId: watchId, status: "retry")
    try queue.receive(BILWearableDiaryWire.encode(retry))
    XCTAssertEqual(queue.pending, [read])
    XCTAssertEqual(queue.waterMl, 100)
    let current = BILWearableDiaryResponse(id: read.id, watchId: watchId, status: "ready",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, waterMl: 650, quickCalorieV: 1)
    try queue.receive(BILWearableDiaryWire.encode(current))
    XCTAssertEqual(queue.waterMl, 650, "The phone total may include newer entries outside the Watch.")
    XCTAssertEqual(queue.ticket?.quickCalorieV, 1)
    XCTAssertTrue(queue.pending.isEmpty)
    try queue.receive(BILWearableDiaryWire.encode(stored))
    XCTAssertFalse(try queue.refreshWaterSummary(at: start + 5))
  }

  func testWaterRefreshCoalescesPendingWritesAndPreservesSavedFeedback() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue, quickCalorieV: 1)
    try queue.water(250, at: start + 1)
    try queue.water(350, at: start + 2)
    let first = try XCTUnwrap(queue.pending.first)
    let second = try XCTUnwrap(queue.pending.last)
    try queue.receive(BILWearableDiaryWire.encode(
      BILWearableDiaryResponse(id: first.id, watchId: watchId, status: "stored")))
    XCTAssertFalse(try queue.refreshWaterSummary(at: start + 3))
    try queue.receive(BILWearableDiaryWire.encode(
      BILWearableDiaryResponse(id: second.id, watchId: watchId, status: "stored")))
    XCTAssertTrue(try queue.refreshWaterSummary(at: start + 4))
    let read = try XCTUnwrap(queue.pending.first)
    XCTAssertEqual(queue.lastStatus, "stored")

    // A new write may be confirmed while the previous automatic read is in flight.
    try queue.water(500, at: start + 5)
    let third = try XCTUnwrap(queue.pending.last)
    try queue.receive(BILWearableDiaryWire.encode(
      BILWearableDiaryResponse(id: third.id, watchId: watchId, status: "stored")))
    XCTAssertFalse(try queue.refreshWaterSummary(at: start + 6))
    try queue.receive(BILWearableDiaryWire.encode(BILWearableDiaryResponse(id: read.id,
      watchId: watchId, status: "ready", epoch: epoch, dayKey: "2026-11-01",
      dayTicket: "opaque-signed-day-ticket", dayStartsAtMs: start, dayEndsAtMs: end,
      waterMl: 600, quickCalorieV: 1)))
    XCTAssertEqual(queue.lastStatus, "stored")
    XCTAssertTrue(try queue.refreshWaterSummary(at: start + 7))
    XCTAssertNotEqual(queue.pending.first?.id, read.id)
  }

  func testStoredWaterFromRetiredPairDoesNotFetchOrChangeCurrentTotal() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    try queue.water(500, at: start + 1)
    let old = try XCTUnwrap(queue.pending.first)
    try paired(&queue, day: "2026-11-02", epoch: nextEpoch)
    try queue.receive(BILWearableDiaryWire.encode(
      BILWearableDiaryResponse(id: old.id, watchId: watchId, status: "stored")))
    XCTAssertFalse(try queue.refreshWaterSummary(at: start + 2))
    XCTAssertEqual(queue.ticket?.epoch, nextEpoch)
    XCTAssertEqual(queue.waterMl, 0)
  }

  func testLateAutomaticWaterSnapshotCannotRestoreRetiredPair() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    try queue.water(250, at: start + 1)
    let water = try XCTUnwrap(queue.pending.first)
    try queue.receive(BILWearableDiaryWire.encode(
      BILWearableDiaryResponse(id: water.id, watchId: watchId, status: "stored")))
    XCTAssertTrue(try queue.refreshWaterSummary(at: start + 2))
    let read = try XCTUnwrap(queue.pending.first)
    try paired(&queue, day: "2026-11-02", epoch: nextEpoch)
    let stale = BILWearableDiaryResponse(id: read.id, watchId: watchId, status: "ready",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, waterMl: 250)
    try queue.receive(BILWearableDiaryWire.encode(stale))
    XCTAssertEqual(queue.ticket?.epoch, nextEpoch)
    XCTAssertEqual(queue.waterMl, 0)
    XCTAssertTrue(queue.pending.isEmpty)
    XCTAssertNil(queue.waterSummaryRefreshId)
  }

  func testNewPairDoesNotReassignOldQueuedWaterOrAllowStaleReplyToResetTicket() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    try queue.water(500, at: start + 1)
    let old = try XCTUnwrap(queue.pending.first)
    try paired(&queue, day: "2026-11-02", epoch: nextEpoch)
    XCTAssertEqual(queue.pending.first, old)
    let rejected = BILWearableDiaryResponse(id: old.id, watchId: watchId, status: "rejected")
    try queue.receive(BILWearableDiaryWire.encode(rejected))
    XCTAssertEqual(queue.ticket?.epoch, nextEpoch)
    XCTAssertEqual(queue.ticket?.dayKey, "2026-11-02")
    XCTAssertTrue(queue.pending.isEmpty)
    try queue.receive(BILWearableDiaryWire.encode(rejected))
    XCTAssertEqual(queue.ticket?.epoch, nextEpoch)
  }

  func testPhoneInboxIsDurableUntilExplicitAckAndRejectsChangedIDAndWrongWatchReply() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    try queue.water(250, at: start)
    let request = try XCTUnwrap(queue.pending.first)
    let body = try BILWearableDiaryWire.encode(request)
    var mailbox = BILWearableDiaryPhoneMailbox(peer: UUID().uuidString.lowercased())
    try mailbox.receive(body)
    try mailbox.receive(body)
    XCTAssertEqual(mailbox.inbox.count, 1)
    var changed = request
    changed.amountMl = 500
    XCTAssertThrowsError(try mailbox.receive(BILWearableDiaryWire.encode(changed)))
    let wrong = BILWearableDiaryResponse(id: request.id,
      watchId: "22222222-2222-4222-8222-222222222222", status: "stored")
    XCTAssertThrowsError(try mailbox.reply(BILWearableDiaryWire.encode(wrong)))
    let stored = BILWearableDiaryResponse(id: request.id, watchId: watchId, status: "stored")
    try mailbox.reply(BILWearableDiaryWire.encode(stored))
    XCTAssertEqual(mailbox.inbox.count, 1, "Queuing a reply must not acknowledge incoming data")
    let restored = try JSONDecoder().decode(BILWearableDiaryPhoneMailbox.self, from: JSONEncoder().encode(mailbox))
    XCTAssertEqual(restored.inbox, mailbox.inbox)
    mailbox.acknowledge(request.id)
    XCTAssertTrue(mailbox.inbox.isEmpty)
    XCTAssertEqual(mailbox.replies.count, 1, "Acknowledgment must preserve the durable response")
  }

  func testBoundedQueueFailsWithoutEvictionAndRejectsUnexpectedOwnerFields() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    for _ in 0..<BILWearableDiaryWire.maximumPending { try queue.water(250, at: start) }
    let pending = queue.pending
    XCTAssertThrowsError(try queue.water(250, at: start))
    XCTAssertEqual(queue.pending, pending)
    let body = try BILWearableDiaryWire.encode(pending[0])
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
    object["ownerId"] = "must-never-be-stored"
    let unexpected = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object), encoding: .utf8))
    var mailbox = BILWearableDiaryPhoneMailbox(peer: UUID().uuidString.lowercased())
    XCTAssertThrowsError(try mailbox.receive(unexpected))
    XCTAssertTrue(mailbox.inbox.isEmpty)
  }

  func testInvalidTicketKeepsEpochAndRefreshWhileRetiredPairDisablesOnlyMatchingEpoch() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue)
    try queue.water(250, at: start)
    let capture = try XCTUnwrap(queue.pending.first)
    let invalid = BILWearableDiaryResponse(id: capture.id, watchId: watchId, status: "rejected", reason: "invalid_ticket")
    try queue.receive(BILWearableDiaryWire.encode(invalid))
    XCTAssertEqual(queue.ticket?.epoch, epoch)
    XCTAssertTrue(queue.requiresDayRefresh)
    XCTAssertThrowsError(try queue.water(250, at: start))
    try queue.refresh(at: end + 1)
    let refresh = try XCTUnwrap(queue.pending.first)
    let retired = BILWearableDiaryResponse(id: refresh.id, watchId: watchId, status: "rejected", reason: "pairing_required")
    try queue.receive(BILWearableDiaryWire.encode(retired))
    XCTAssertNil(queue.ticket)
  }

  func testSnapshotsCannotEnterDurableOutboxAndLostImmediateAckDoesNotResetNewPair() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try queue.pair(at: start)
    let request = try XCTUnwrap(queue.pending.first)
    let snapshot = BILWearableDiaryResponse(id: request.id, watchId: watchId, status: "paired",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, waterMl: 0)
    let body = try BILWearableDiaryWire.encode(snapshot)
    var mailbox = BILWearableDiaryPhoneMailbox(peer: UUID().uuidString.lowercased())
    try mailbox.receive(BILWearableDiaryWire.encode(request))
    XCTAssertThrowsError(try mailbox.reply(body))
    XCTAssertTrue(mailbox.replies.isEmpty)
    XCTAssertEqual(mailbox.inbox.count, 1)
    XCTAssertTrue(try queue.receive(body))
    try paired(&queue, day: "2026-11-02", epoch: nextEpoch)
    XCTAssertTrue(try queue.receive(body), "Lost immediate ack may be confirmed again without applying old values")
    XCTAssertEqual(queue.ticket?.epoch, nextEpoch)
    XCTAssertEqual(queue.ticket?.dayKey, "2026-11-02")
    let forbidden = BILWearableDiaryResponse(id: request.id, watchId: watchId, status: "stored", waterMl: 0)
    XCTAssertThrowsError(try forbidden.validate())
  }

  func testProtectedStoreRoundTripAndBackupExclusion() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try BILWearableDiaryStore<BILWearableDiaryWatchQueue>(directory: directory, name: "queue.json")
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try queue.pair(at: start)
    try store.save(queue)
    XCTAssertEqual(try store.load(or: queue).pending, queue.pending)
    XCTAssertEqual(try store.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    XCTAssertEqual(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    let protection = try store.url.resourceValues(forKeys: [.fileProtectionKey]).fileProtection
    XCTAssertEqual(protection, URLFileProtection.completeUntilFirstUserAuthentication)
  }

  func testNutritionCapabilityMaintainsLegacyRequestsAndNeverAppearsOnWater() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try queue.pair(at: start)
    XCTAssertEqual(queue.pending.first?.nutritionV, 1)
    try paired(&queue)
    try queue.refresh(at: start + 1)
    XCTAssertEqual(queue.pending.first?.nutritionV, 1)
    try queue.water(250, at: start + 2)
    let water = try XCTUnwrap(queue.pending.first { $0.type == "water" })
    XCTAssertNil(water.nutritionV)
    var invalidWater = water
    invalidWater.nutritionV = 1
    XCTAssertThrowsError(try invalidWater.validate())
    let legacy = BILWearableDiaryRequest(type: "pair", id: UUID().uuidString.lowercased(),
      watchId: watchId, occurredAtMs: start)
    XCTAssertNil(try BILWearableDiaryWire.request(BILWearableDiaryWire.encode(legacy)).nutritionV)
    var future = legacy
    future.nutritionV = 2
    XCTAssertThrowsError(try future.validate())
  }

  func testNutritionWirePreservesSignedRemainingZeroAndNullableOmittedMetrics() throws {
    let id = UUID().uuidString.lowercased()
    var response = BILWearableDiaryResponse(id: id, watchId: watchId, status: "ready",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end)
    XCTAssertNil(try BILWearableDiaryWire.response(BILWearableDiaryWire.encode(response)).nutrition)
    response.nutrition = BILWearableDiaryNutrition(expiresAtMs: end, remainingKcal: -75, carbsGrams: 0)
    let decoded = try BILWearableDiaryWire.response(BILWearableDiaryWire.encode(response))
    XCTAssertEqual(decoded.nutrition?.remainingKcal, -75)
    XCTAssertEqual(decoded.nutrition?.carbsGrams, 0)
    XCTAssertNil(decoded.nutrition?.proteinGrams)
    XCTAssertNil(decoded.nutrition?.fatGrams)
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(BILWearableDiaryWire.encode(response).utf8)) as? [String: Any])
    object["nutrition"] = ["expiresAtMs": end, "remainingKcal": NSNull(), "proteinGrams": 4.5]
    let body = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object), encoding: .utf8))
    let partial = try BILWearableDiaryWire.response(body).nutrition
    XCTAssertNil(partial?.remainingKcal)
    XCTAssertEqual(partial?.proteinGrams, 4.5)
    XCTAssertNil(partial?.carbsGrams)
  }

  func testNutritionWireRejectsMalformedUnknownAndNonfiniteValues() throws {
    let response = BILWearableDiaryResponse(id: UUID().uuidString.lowercased(), watchId: watchId, status: "ready",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end)
    let base = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(BILWearableDiaryWire.encode(response).utf8)) as? [String: Any])
    let invalid: [Any] = [NSNull(), ["expiresAtMs": end],
      ["expiresAtMs": end, "remainingKcal": NSNull()],
      ["expiresAtMs": 0, "remainingKcal": 0], ["expiresAtMs": end + 1, "remainingKcal": 0],
      ["expiresAtMs": 1.25, "remainingKcal": 0], ["expiresAtMs": true, "remainingKcal": 0],
      ["expiresAtMs": end, "carbsGrams": NSNull()], ["expiresAtMs": end, "carbsGrams": -1],
      ["expiresAtMs": end, "carbsGrams": true], ["expiresAtMs": end, "remainingKcal": 1.5],
      ["expiresAtMs": end, "remainingKcal": "0"],
      ["expiresAtMs": end, "carbsGrams": 0, "ownerId": "never-accepted"]]
    for nutrition in invalid {
      var object = base
      object["nutrition"] = nutrition
      let body = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object), encoding: .utf8))
      XCTAssertThrowsError(try BILWearableDiaryWire.response(body))
    }
    for value in [Double.infinity, -Double.infinity, Double.nan, -1] {
      XCTAssertThrowsError(try BILWearableDiaryNutrition(expiresAtMs: end, carbsGrams: value).validate(dayEndsAtMs: end))
    }
  }

  func testNutritionNeverEntersDurableReceiptOrWatchQueueAndNeedsOptIn() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try queue.pair(at: start)
    let request = try XCTUnwrap(queue.pending.first)
    let nutrition = BILWearableDiaryNutrition(expiresAtMs: end, remainingKcal: 0, carbsGrams: 0)
    let snapshot = BILWearableDiaryResponse(id: request.id, watchId: watchId, status: "paired",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, nutrition: nutrition)
    var mailbox = BILWearableDiaryPhoneMailbox(peer: UUID().uuidString.lowercased())
    try mailbox.receive(BILWearableDiaryWire.encode(request))
    XCTAssertThrowsError(try mailbox.reply(BILWearableDiaryWire.encode(snapshot)))
    XCTAssertTrue(mailbox.replies.isEmpty)
    XCTAssertTrue(try queue.receive(BILWearableDiaryWire.encode(snapshot)))
    let persisted = try XCTUnwrap(String(data: JSONEncoder().encode(queue), encoding: .utf8))
    for field in ["\"nutrition\":", "remainingKcal", "carbsGrams", "proteinGrams", "fatGrams", "expiresAtMs"] {
      XCTAssertFalse(persisted.contains(field), "Nutrition cannot enter the persistent Watch queue")
    }
    let restored = try JSONDecoder().decode(BILWearableDiaryWatchQueue.self, from: Data(persisted.utf8))
    XCTAssertEqual(restored.ticket, queue.ticket)
    XCTAssertTrue(BILWearableDiaryLiveNutrition().isEmpty)
    for status in ["stored", "rejected", "retry"] {
      let receipt = BILWearableDiaryResponse(id: request.id, watchId: watchId, status: status, nutrition: nutrition)
      XCTAssertFalse(receipt.isDurableReceipt)
      XCTAssertThrowsError(try receipt.validate())
    }
    var legacy = BILWearableDiaryWatchQueue(watchId: watchId)
    var oldRequest = request
    oldRequest.nutritionV = nil
    legacy.pending = [oldRequest]
    XCTAssertThrowsError(try legacy.receive(BILWearableDiaryWire.encode(snapshot)))
  }

  func testLiveNutritionExpiresAndCannotReviveAfterForegroundScopeInvalidation() throws {
    let ticket = BILWearableDiaryTicket(epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end)
    var response = BILWearableDiaryResponse(id: UUID().uuidString.lowercased(), watchId: watchId, status: "ready",
      epoch: epoch, dayKey: ticket.dayKey, dayTicket: ticket.dayTicket,
      dayStartsAtMs: start, dayEndsAtMs: end,
      nutrition: BILWearableDiaryNutrition(expiresAtMs: start + 500, remainingKcal: -5, fatGrams: 0))
    var live = BILWearableDiaryLiveNutrition()
    live.replace(from: response, ticket: ticket, wasPending: true, foreground: true, at: start)
    XCTAssertEqual(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: true, at: start + 499)?.remainingKcal, -5)
    XCTAssertNil(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: true, at: start + 500))
    XCTAssertNil(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: false, at: start))
    XCTAssertNil(live.visible(ticket: ticket, requiresDayRefresh: true, foreground: true, at: start))
    let other = BILWearableDiaryTicket(epoch: nextEpoch, dayKey: ticket.dayKey, dayTicket: ticket.dayTicket,
      dayStartsAtMs: start, dayEndsAtMs: end)
    XCTAssertNil(live.visible(ticket: other, requiresDayRefresh: false, foreground: true, at: start))
    live.clear()
    live.replace(from: response, ticket: ticket, wasPending: false, foreground: true, at: start)
    XCTAssertTrue(live.isEmpty, "A duplicate accepted ID cannot restore a cleared snapshot")
    response.nutrition = BILWearableDiaryNutrition(expiresAtMs: end, carbsGrams: 0)
    live.replace(from: response, ticket: ticket, wasPending: true, foreground: true, at: start)
    XCTAssertNotNil(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: true, at: end - 1))
    XCTAssertNil(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: true, at: end))
    response.nutrition = nil
    live.replace(from: response, ticket: ticket, wasPending: true, foreground: true, at: start)
    XCTAssertTrue(live.isEmpty, "A new response without paid metrics clears the previous values")
  }

  func testQuickCalorieCapabilityPersistsOnlyWithBoundTicketAndKeepsLegacyReadable() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try queue.pair(at: start)
    XCTAssertEqual(queue.pending.first?.quickCalorieV, 1)
    try paired(&queue, quickCalorieV: 1)
    XCTAssertEqual(queue.ticket?.quickCalorieV, 1)
    let restored = try JSONDecoder().decode(BILWearableDiaryWatchQueue.self, from: JSONEncoder().encode(queue))
    XCTAssertEqual(restored.ticket, queue.ticket)
    try queue.refresh(at: start)
    XCTAssertEqual(queue.pending.first?.quickCalorieV, 1)
    let legacy = BILWearableDiaryTicket(epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end)
    XCTAssertNil(try JSONDecoder().decode(BILWearableDiaryTicket.self, from: JSONEncoder().encode(legacy)).quickCalorieV)
    for status in ["stored", "rejected", "retry"] {
      let receipt = BILWearableDiaryResponse(id: UUID().uuidString.lowercased(), watchId: watchId,
        status: status, quickCalorieV: 1)
      XCTAssertFalse(receipt.isDurableReceipt)
      XCTAssertThrowsError(try receipt.validate())
    }
    var old = BILWearableDiaryWatchQueue(watchId: watchId)
    try old.pair(at: start)
    old.pending[0].quickCalorieV = nil
    let unsolicited = BILWearableDiaryResponse(id: old.pending[0].id, watchId: watchId, status: "paired",
      epoch: epoch, dayKey: legacy.dayKey, dayTicket: legacy.dayTicket, dayStartsAtMs: start,
      dayEndsAtMs: end, quickCalorieV: 1)
    XCTAssertThrowsError(try old.receive(BILWearableDiaryWire.encode(unsolicited)))
  }

  func testCalorieReviewCreatesNoOperationUntilConfirmedAndKeepsMealAndInstant() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue, quickCalorieV: 1)
    let ticket = try XCTUnwrap(queue.ticket)
    let review = try BILWearableDiaryCalorieReview(ticket: ticket, amountKcal: 1, mealType: "breakfast")
    XCTAssertTrue(queue.pending.isEmpty, "Editing or cancelling a review must not create a command")
    try queue.calories(review, at: start + 77)
    let capture = try XCTUnwrap(queue.pending.first)
    XCTAssertEqual(capture.type, "calories")
    XCTAssertEqual(capture.amountKcal, 1)
    XCTAssertEqual(capture.mealType, "breakfast")
    XCTAssertEqual(capture.occurredAtMs, start + 77)
    XCTAssertEqual(capture.dayKey, ticket.dayKey)
    XCTAssertEqual(capture.dayTicket, ticket.dayTicket)
    XCTAssertNil(capture.amountMl)
    XCTAssertNil(capture.nutritionV)
    XCTAssertNil(capture.quickCalorieV)
    XCTAssertThrowsError(try BILWearableDiaryCalorieReview(ticket: ticket, amountKcal: 0, mealType: "snack"))
    XCTAssertThrowsError(try BILWearableDiaryCalorieReview(ticket: ticket, amountKcal: 10001, mealType: "snack"))
    XCTAssertThrowsError(try BILWearableDiaryCalorieReview(ticket: ticket, amountKcal: 250, mealType: "brunch"))
  }

  func testCalorieWireValidatesAmountMealAndForbidsWaterFieldsOrCapabilities() throws {
    let valid = BILWearableDiaryRequest(type: "calories", id: UUID().uuidString.lowercased(), watchId: watchId,
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket", occurredAtMs: start,
      amountKcal: 10000, mealType: "dinner")
    for amount in [1, 10000] {
      for meal in ["breakfast", "lunch", "dinner", "snack"] {
        var request = valid
        request.amountKcal = amount
        request.mealType = meal
        XCTAssertEqual(try BILWearableDiaryWire.request(BILWearableDiaryWire.encode(request)), request)
      }
    }
    for amount in [-1, 0, 10001] {
      var request = valid
      request.amountKcal = amount
      XCTAssertThrowsError(try request.validate())
    }
    for variant in 0..<6 {
      var request = valid
      switch variant {
      case 0: request.mealType = "Dinner"
      case 1: request.dayTicket = nil
      case 2: request.amountMl = 250
      case 3: request.nutritionV = 1
      case 4: request.quickCalorieV = 1
      default: request.occurredAtMs = nil
      }
      XCTAssertThrowsError(try request.validate())
    }
    let base = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(BILWearableDiaryWire.encode(valid).utf8)) as? [String: Any])
    for invalid in [1.5, true, "250"] as [Any] {
      var object = base
      object["amountKcal"] = invalid
      let body = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object), encoding: .utf8))
      XCTAssertThrowsError(try BILWearableDiaryWire.request(body))
    }
  }

  func testOfflineCalorieReplayKeepsStableIdAndOriginalDayAndNeverInventsMacros() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue, quickCalorieV: 1)
    let review = try BILWearableDiaryCalorieReview(ticket: XCTUnwrap(queue.ticket), amountKcal: 250, mealType: "dinner")
    try queue.calories(review, at: end - 1)
    let capture = try XCTUnwrap(queue.pending.first)
    let persisted = try JSONEncoder().encode(queue)
    var restored = try JSONDecoder().decode(BILWearableDiaryWatchQueue.self, from: persisted)
    XCTAssertEqual(restored.pending, [capture])
    XCTAssertEqual(restored.pending.first?.occurredAtMs, end - 1)
    let body = try BILWearableDiaryWire.encode(capture)
    for field in ["carbsGrams", "proteinGrams", "fatGrams"] { XCTAssertFalse(body.contains(field)) }
    var mailbox = BILWearableDiaryPhoneMailbox(peer: UUID().uuidString.lowercased())
    try mailbox.receive(body)
    try mailbox.receive(body)
    XCTAssertEqual(mailbox.inbox.count, 1)
    var conflict = capture
    conflict.amountKcal = 350
    XCTAssertThrowsError(try mailbox.receive(BILWearableDiaryWire.encode(conflict)))
    let retry = BILWearableDiaryResponse(id: capture.id, watchId: watchId, status: "retry")
    try restored.receive(BILWearableDiaryWire.encode(retry))
    XCTAssertEqual(restored.pending, [capture])
    let stored = BILWearableDiaryResponse(id: capture.id, watchId: watchId, status: "stored")
    try restored.receive(BILWearableDiaryWire.encode(stored))
    XCTAssertTrue(restored.pending.isEmpty)
    XCTAssertEqual(restored.lastStatus, "calories_stored")
    XCTAssertEqual(restored.waterMl, 0, "A calorie-only receipt cannot change water or nutrient totals")
  }

  func testCalorieConfirmationRejectsExpiredClosedOrChangedTicketWithoutReassignment() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue, quickCalorieV: 1)
    let ticket = try XCTUnwrap(queue.ticket)
    let review = try BILWearableDiaryCalorieReview(ticket: ticket, amountKcal: 10000, mealType: "snack")
    XCTAssertThrowsError(try queue.calories(review, at: end))
    XCTAssertThrowsError(try queue.calories(review, at: start - 1))
    queue.requiresDayRefresh = true
    XCTAssertThrowsError(try queue.calories(review, at: start))
    queue.requiresDayRefresh = false
    queue.ticket = BILWearableDiaryTicket(epoch: nextEpoch, dayKey: ticket.dayKey, dayTicket: "new-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, quickCalorieV: 1)
    XCTAssertThrowsError(try queue.calories(review, at: start))
    XCTAssertTrue(queue.pending.isEmpty)
    let unavailable = BILWearableDiaryTicket(epoch: epoch, dayKey: ticket.dayKey, dayTicket: ticket.dayTicket,
      dayStartsAtMs: start, dayEndsAtMs: end)
    XCTAssertThrowsError(try BILWearableDiaryCalorieReview(ticket: unavailable, amountKcal: 250, mealType: "snack"))
  }

  private func foodOffer(_ name: String = "Synthetic food", quantity: Double = 1.25,
                         unit: String = "portion", calories: Double? = nil,
                         token: String = "opaque-food-ticket") -> BILWearableDiaryFoodOffer {
    BILWearableDiaryFoodOffer(name: name, quantity: quantity, unit: unit, caloriesKcal: calories, offerTicket: token)
  }

  func testFamiliarFoodCapabilityAndOptionalResponseRemainBackwardsCompatible() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try queue.pair(at: start)
    XCTAssertEqual(queue.pending.first?.familiarFoodV, 1)
    let foods = BILWearableDiaryFamiliarFoods(expiresAtMs: end, items: [foodOffer(calories: 0)])
    try paired(&queue, familiarFoods: foods)
    try queue.refresh(at: start)
    XCTAssertEqual(queue.pending.first?.familiarFoodV, 1)
    let ready = BILWearableDiaryResponse(id: queue.pending[0].id, watchId: watchId, status: "ready",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket",
      dayStartsAtMs: start, dayEndsAtMs: end, familiarFoods: foods)
    XCTAssertEqual(try BILWearableDiaryWire.response(BILWearableDiaryWire.encode(ready)).familiarFoods, foods)
    queue.pending[0].familiarFoodV = nil
    XCTAssertThrowsError(try queue.receive(BILWearableDiaryWire.encode(ready)))
    var legacy = ready
    legacy.familiarFoods = nil
    XCTAssertNil(try BILWearableDiaryWire.response(BILWearableDiaryWire.encode(legacy)).familiarFoods)
  }

  func testFamiliarFoodBoundsUseUnicodePointsAndPreserveUnknownCalories() throws {
    try foodOffer(String(repeating: "🍚", count: 100), unit: String(repeating: "غ", count: 24), calories: 0).validate()
    XCTAssertNil(foodOffer().caloriesKcal)
    for name in ["", "  ", String(repeating: "e\u{0301}", count: 51)] {
      XCTAssertThrowsError(try foodOffer(name).validate())
    }
    for quantity in [0, -1, 100001, Double.infinity, Double.nan] {
      XCTAssertThrowsError(try foodOffer(quantity: quantity).validate())
    }
    for unit in ["", "  ", String(repeating: "g", count: 25)] {
      XCTAssertThrowsError(try foodOffer(unit: unit).validate())
    }
    for calories in [-1, Double.infinity, Double.nan] { XCTAssertThrowsError(try foodOffer(calories: calories).validate()) }
    XCTAssertThrowsError(try foodOffer(token: String(repeating: "x", count: 513)).validate())
    try BILWearableDiaryFamiliarFoods(expiresAtMs: end, items: []).validate(dayEndsAtMs: end)
    try BILWearableDiaryFamiliarFoods(expiresAtMs: end, items: Array(repeating: foodOffer(), count: 5)).validate(dayEndsAtMs: end)
    XCTAssertThrowsError(try BILWearableDiaryFamiliarFoods(expiresAtMs: end, items: Array(repeating: foodOffer(), count: 6)).validate(dayEndsAtMs: end))
    XCTAssertThrowsError(try BILWearableDiaryFamiliarFoods(expiresAtMs: end + 1, items: []).validate(dayEndsAtMs: end))
  }

  func testFamiliarFoodWireRejectsNullUnknownAndMalformedFields() throws {
    let response = BILWearableDiaryResponse(id: UUID().uuidString.lowercased(), watchId: watchId, status: "ready",
      epoch: epoch, dayKey: "2026-11-01", dayTicket: "opaque-signed-day-ticket", dayStartsAtMs: start, dayEndsAtMs: end)
    let base = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(BILWearableDiaryWire.encode(response).utf8)) as? [String: Any])
    let item: [String: Any] = ["name": "Synthetic food", "quantity": 1.25, "unit": "portion", "offerTicket": "opaque-food-ticket"]
    var badItems = [[String: Any]]()
    for bad in [true, "1.25", NSNull()] as [Any] { var value = item; value["quantity"] = bad; badItems.append(value) }
    var nullCalories = item; nullCalories["caloriesKcal"] = NSNull(); badItems.append(nullCalories)
    var unknown = item; unknown["ownerId"] = "not-accepted"; badItems.append(unknown)
    for bad in badItems {
      var object = base; object["familiarFoods"] = ["expiresAtMs": end, "items": [bad]]
      let body = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object), encoding: .utf8))
      XCTAssertThrowsError(try BILWearableDiaryWire.response(body))
    }
    for bad in [NSNull(), ["expiresAtMs": end, "items": [], "extra": true], ["expiresAtMs": 1.5, "items": []],
                ["expiresAtMs": 0, "items": []]] as [Any] {
      var object = base; object["familiarFoods"] = bad
      let body = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: object), encoding: .utf8))
      XCTAssertThrowsError(try BILWearableDiaryWire.response(body))
    }
  }

  func testConfirmedFoodCommandStoresOnlyOpaqueOfferMealAndOriginalCapture() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    let foods = BILWearableDiaryFamiliarFoods(expiresAtMs: end, items: [foodOffer(calories: 123.5)])
    try paired(&queue, familiarFoods: foods)
    let review = try BILWearableDiaryFoodReview(ticket: XCTUnwrap(queue.ticket), offer: foods.items[0],
      expiresAtMs: end, mealType: "lunch")
    XCTAssertTrue(queue.pending.isEmpty, "Selecting/reviewing an offer is not a diary command")
    try queue.food(review, at: end - 1)
    let request = try XCTUnwrap(queue.pending.first)
    let encoded = try BILWearableDiaryWire.encode(request)
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(encoded.utf8)) as? [String: Any])
    XCTAssertEqual(Set(object.keys), Set(["v", "type", "id", "watchId", "epoch", "dayKey", "dayTicket", "occurredAtMs", "mealType", "offerTicket"]))
    XCTAssertEqual(request.offerTicket, foods.items[0].offerTicket)
    XCTAssertEqual(request.mealType, "lunch")
    XCTAssertEqual(request.occurredAtMs, end - 1)
    XCTAssertEqual(try BILWearableDiaryWire.request(encoded), request)
    for mode in 0..<4 {
      var invalid = request
      switch mode { case 0: invalid.amountKcal = 250; case 1: invalid.familiarFoodV = 1
      case 2: invalid.amountMl = 250; default: invalid.mealType = "brunch" }
      XCTAssertThrowsError(try invalid.validate())
    }
    let persisted = try XCTUnwrap(String(data: JSONEncoder().encode(queue), encoding: .utf8))
    for field in ["Synthetic food", "\"quantity\"", "\"unit\"", "\"caloriesKcal\"", "\"familiarFoods\""] { XCTAssertFalse(persisted.contains(field)) }
    let snapshot = BILWearableDiaryResponse(id: UUID().uuidString.lowercased(), watchId: watchId, status: "stored", familiarFoods: foods)
    XCTAssertFalse(snapshot.isDurableReceipt)
    XCTAssertThrowsError(try snapshot.validate())
  }

  func testFoodReplayIsStableAndFoodChangedRequiresRefreshWithoutReassignment() throws {
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    let foods = BILWearableDiaryFamiliarFoods(expiresAtMs: end, items: [foodOffer()])
    try paired(&queue, familiarFoods: foods)
    let review = try BILWearableDiaryFoodReview(ticket: XCTUnwrap(queue.ticket), offer: foods.items[0], expiresAtMs: end, mealType: "dinner")
    try queue.food(review, at: end - 1)
    let capture = try XCTUnwrap(queue.pending.first)
    var restored = try JSONDecoder().decode(BILWearableDiaryWatchQueue.self, from: JSONEncoder().encode(queue))
    XCTAssertEqual(restored.pending, [capture])
    try restored.receive(BILWearableDiaryWire.encode(BILWearableDiaryResponse(id: capture.id, watchId: watchId, status: "retry")))
    XCTAssertEqual(restored.pending, [capture])
    try restored.receive(BILWearableDiaryWire.encode(BILWearableDiaryResponse(id: capture.id, watchId: watchId, status: "rejected", reason: "food_changed")))
    XCTAssertTrue(restored.pending.isEmpty)
    XCTAssertEqual(restored.lastStatus, "food_changed")
    XCTAssertEqual(restored.ticket, queue.ticket)
    try queue.receive(BILWearableDiaryWire.encode(BILWearableDiaryResponse(id: capture.id, watchId: watchId, status: "stored")))
    XCTAssertEqual(queue.lastStatus, "food_stored")
    XCTAssertEqual(queue.waterMl, 0)
  }

  func testFamiliarFoodPresentationAndReviewExpireAndCannotReviveOnDuplicateAck() throws {
    let foods = BILWearableDiaryFamiliarFoods(expiresAtMs: start + 500, items: [foodOffer()])
    var queue = BILWearableDiaryWatchQueue(watchId: watchId)
    try paired(&queue, familiarFoods: foods)
    let ticket = try XCTUnwrap(queue.ticket)
    let response = BILWearableDiaryResponse(id: UUID().uuidString.lowercased(), watchId: watchId, status: "ready",
      epoch: epoch, dayKey: ticket.dayKey, dayTicket: ticket.dayTicket, dayStartsAtMs: start,
      dayEndsAtMs: end, familiarFoods: foods)
    var live = BILWearableDiaryLiveFamiliarFoods()
    live.replace(from: response, ticket: ticket, wasPending: true, foreground: true, at: start)
    XCTAssertEqual(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: true, at: start + 499), foods)
    XCTAssertNil(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: true, at: start + 500))
    XCTAssertNil(live.visible(ticket: ticket, requiresDayRefresh: false, foreground: false, at: start))
    XCTAssertNil(live.visible(ticket: ticket, requiresDayRefresh: true, foreground: true, at: start))
    let review = try BILWearableDiaryFoodReview(ticket: ticket, offer: foods.items[0], expiresAtMs: foods.expiresAtMs, mealType: "snack")
    XCTAssertThrowsError(try queue.food(review, at: foods.expiresAtMs))
    live.clear()
    live.replace(from: response, ticket: ticket, wasPending: false, foreground: true, at: start)
    XCTAssertTrue(live.isEmpty, "A lost-ack duplicate must not revive private food names/portions")
    XCTAssertTrue(queue.pending.isEmpty)
  }
}
