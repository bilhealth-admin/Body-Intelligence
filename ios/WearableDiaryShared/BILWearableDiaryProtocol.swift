import Foundation

// This transport contains no account identifier or authorization decision.
enum BILWearableDiaryWire {
  static let key = "bilWearableDiary"
  static let maximumBodyBytes = 8192
  static let maximumPending = 64

  static func uuid(_ value: String) -> Bool {
    UUID(uuidString: value)?.uuidString.lowercased() == value
  }

  static func epoch(_ value: String) -> Bool {
    value.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil
  }

  static func day(_ value: String) -> Bool {
    guard value.range(of: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil else { return false }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.isLenient = false
    guard let date = formatter.date(from: value) else { return false }
    return formatter.string(from: date) == value
  }

  static func decode<T: Decodable>(_ body: String, as type: T.Type) throws -> T {
    let data = Data(body.utf8)
    guard data.count <= maximumBodyBytes else { throw BILWearableDiaryError.invalid }
    return try JSONDecoder().decode(type, from: data)
  }

  static func request(_ body: String) throws -> BILWearableDiaryRequest {
    try checkKeys(body, allowed: ["v", "type", "id", "watchId", "epoch", "dayKey", "dayTicket", "occurredAtMs", "amountMl", "nutritionV", "quickCalorieV", "familiarFoodV", "amountKcal", "mealType", "offerTicket"])
    let value = try decode(body, as: BILWearableDiaryRequest.self)
    try value.validate()
    return value
  }

  static func response(_ body: String) throws -> BILWearableDiaryResponse {
    let object = try checkKeys(body, allowed: ["v", "id", "watchId", "status", "reason", "epoch", "dayKey", "dayTicket", "dayStartsAtMs", "dayEndsAtMs", "waterMl", "nutrition", "quickCalorieV", "familiarFoods"])
    if let nutrition = object["nutrition"], !(nutrition is [String: Any]) { throw BILWearableDiaryError.invalid }
    if let foods = object["familiarFoods"], !(foods is [String: Any]) { throw BILWearableDiaryError.invalid }
    let value = try decode(body, as: BILWearableDiaryResponse.self)
    try value.validate()
    return value
  }

  @discardableResult
  private static func checkKeys(_ body: String, allowed: Set<String>) throws -> [String: Any] {
    let data = Data(body.utf8)
    guard data.count <= maximumBodyBytes,
          let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          Set(object.keys).isSubset(of: allowed) else { throw BILWearableDiaryError.invalid }
    return object
  }

  static func encode<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let data = try encoder.encode(value)
    guard data.count <= maximumBodyBytes, let body = String(data: data, encoding: .utf8) else {
      throw BILWearableDiaryError.invalid
    }
    return body
  }

  static func nowMs(_ date: Date = Date()) -> Int64 {
    Int64(date.timeIntervalSince1970 * 1000)
  }
}

enum BILWearableDiaryError: Error { case invalid, full, changed, storage }

struct BILWearableDiaryRequest: Codable, Equatable {
  var v = 1
  let type: String
  let id: String
  let watchId: String
  var epoch: String?
  var dayKey: String?
  var dayTicket: String?
  var occurredAtMs: Int64?
  var amountMl: Int?
  var nutritionV: Int?
  var quickCalorieV: Int?
  var familiarFoodV: Int?
  var amountKcal: Int?
  var mealType: String?
  var offerTicket: String?

  func validate() throws {
    guard v == 1, ["pair", "refresh", "water", "calories", "food"].contains(type),
          BILWearableDiaryWire.uuid(id), BILWearableDiaryWire.uuid(watchId) else {
      throw BILWearableDiaryError.invalid
    }
    if let epoch, !BILWearableDiaryWire.epoch(epoch) { throw BILWearableDiaryError.invalid }
    if let dayKey, !BILWearableDiaryWire.day(dayKey) { throw BILWearableDiaryError.invalid }
    if let dayTicket, dayTicket.isEmpty || dayTicket.utf8.count > 4096 { throw BILWearableDiaryError.invalid }
    if type == "pair", occurredAtMs == nil { throw BILWearableDiaryError.invalid }
    if let nutritionV, nutritionV != 1 || !["pair", "refresh"].contains(type) {
      throw BILWearableDiaryError.invalid
    }
    if let quickCalorieV, quickCalorieV != 1 || !["pair", "refresh"].contains(type) {
      throw BILWearableDiaryError.invalid
    }
    if let familiarFoodV, familiarFoodV != 1 || !["pair", "refresh"].contains(type) {
      throw BILWearableDiaryError.invalid
    }
    if type == "water" || type == "calories" || type == "food" {
      guard epoch != nil, dayKey != nil, dayTicket != nil, occurredAtMs != nil else {
        throw BILWearableDiaryError.invalid
      }
    }
    if type == "water" {
      guard epoch != nil, dayKey != nil, dayTicket != nil, occurredAtMs != nil,
            [250, 350, 500].contains(amountMl ?? -1), amountKcal == nil, mealType == nil else {
        throw BILWearableDiaryError.invalid
      }
    } else if type == "calories" {
      guard let amountKcal, (1...10000).contains(amountKcal), let mealType,
            ["breakfast", "lunch", "dinner", "snack"].contains(mealType), amountMl == nil else {
        throw BILWearableDiaryError.invalid
      }
    } else if type == "food" {
      guard let mealType, ["breakfast", "lunch", "dinner", "snack"].contains(mealType),
            let offerTicket, !offerTicket.isEmpty, offerTicket.unicodeScalars.count <= 512,
            amountMl == nil, amountKcal == nil else { throw BILWearableDiaryError.invalid }
    } else if amountKcal != nil || mealType != nil { throw BILWearableDiaryError.invalid }
    if type != "food", offerTicket != nil { throw BILWearableDiaryError.invalid }
    if let occurredAtMs, occurredAtMs < 0 || occurredAtMs > 9_007_199_254_740_991 {
      throw BILWearableDiaryError.invalid
    }
  }
}

struct BILWearableDiaryResponse: Codable {
  var v = 1
  let id: String
  let watchId: String
  let status: String
  var reason: String?
  var epoch: String?
  var dayKey: String?
  var dayTicket: String?
  var dayStartsAtMs: Int64?
  var dayEndsAtMs: Int64?
  var waterMl: Int?
  var nutrition: BILWearableDiaryNutrition?
  var quickCalorieV: Int?
  var familiarFoods: BILWearableDiaryFamiliarFoods?

  var isDurableReceipt: Bool {
    ["stored", "rejected", "retry"].contains(status) && epoch == nil && dayKey == nil &&
      dayTicket == nil && dayStartsAtMs == nil && dayEndsAtMs == nil && waterMl == nil && nutrition == nil && quickCalorieV == nil && familiarFoods == nil
  }

  func validate() throws {
    guard v == 1, BILWearableDiaryWire.uuid(id), BILWearableDiaryWire.uuid(watchId),
          ["paired", "ready", "stored", "rejected", "retry"].contains(status) else {
      throw BILWearableDiaryError.invalid
    }
    if let reason, !["pairing_required", "pairing_window_closed", "invalid_ticket", "diary_closed",
                    "operation_conflict", "request_from_future", "owner_unavailable",
                    "storage_unavailable", "day_unavailable", "food_changed"].contains(reason) {
      throw BILWearableDiaryError.invalid
    }
    if let waterMl, waterMl < 0 { throw BILWearableDiaryError.invalid }
    if let quickCalorieV, quickCalorieV != 1 || !["paired", "ready"].contains(status) {
      throw BILWearableDiaryError.invalid
    }
    if status == "paired" || status == "ready" {
      let day = try ticket()
      try nutrition?.validate(dayEndsAtMs: day.dayEndsAtMs)
      try familiarFoods?.validate(dayEndsAtMs: day.dayEndsAtMs)
    }
    else if !isDurableReceipt { throw BILWearableDiaryError.invalid }
  }

  func ticket() throws -> BILWearableDiaryTicket {
    guard let epoch, BILWearableDiaryWire.epoch(epoch), let dayKey,
          BILWearableDiaryWire.day(dayKey), let dayTicket, !dayTicket.isEmpty,
          dayTicket.utf8.count <= 4096, let start = dayStartsAtMs, let end = dayEndsAtMs,
          start >= 0, start < end, end <= 9_007_199_254_740_991 else {
      throw BILWearableDiaryError.invalid
    }
    return BILWearableDiaryTicket(epoch: epoch, dayKey: dayKey, dayTicket: dayTicket,
                                 dayStartsAtMs: start, dayEndsAtMs: end, quickCalorieV: quickCalorieV)
  }
}

struct BILWearableDiaryTicket: Codable, Equatable {
  let epoch: String
  let dayKey: String
  let dayTicket: String
  let dayStartsAtMs: Int64
  let dayEndsAtMs: Int64
  let quickCalorieV: Int?

  init(epoch: String, dayKey: String, dayTicket: String, dayStartsAtMs: Int64,
       dayEndsAtMs: Int64, quickCalorieV: Int? = nil) {
    self.epoch = epoch
    self.dayKey = dayKey
    self.dayTicket = dayTicket
    self.dayStartsAtMs = dayStartsAtMs
    self.dayEndsAtMs = dayEndsAtMs
    self.quickCalorieV = quickCalorieV
  }

  func contains(_ instant: Int64) -> Bool {
    instant >= dayStartsAtMs && instant < dayEndsAtMs
  }
}

struct BILWearableDiaryEnvelope: Codable, Equatable {
  let id: String
  let watchId: String
  let body: String
}

// This DTO is decoded only for live paired/ready delivery. It is deliberately
// absent from the persistent Watch queue and phone's value-free receipt model.
struct BILWearableDiaryNutrition: Codable, Equatable {
  let expiresAtMs: Int64
  let remainingKcal: Int?
  let carbsGrams: Double?
  let proteinGrams: Double?
  let fatGrams: Double?

  init(expiresAtMs: Int64, remainingKcal: Int? = nil, carbsGrams: Double? = nil,
       proteinGrams: Double? = nil, fatGrams: Double? = nil) {
    self.expiresAtMs = expiresAtMs
    self.remainingKcal = remainingKcal
    self.carbsGrams = carbsGrams
    self.proteinGrams = proteinGrams
    self.fatGrams = fatGrams
  }

  private enum CodingKeys: String, CodingKey, CaseIterable {
    case expiresAtMs, remainingKcal, carbsGrams, proteinGrams, fatGrams
  }

  init(from decoder: Decoder) throws {
    let all = try decoder.container(keyedBy: BILWearableDiaryCodingKey.self)
    guard Set(all.allKeys.map(\.stringValue)).isSubset(of: Set(CodingKeys.allCases.map(\.rawValue))) else {
      throw BILWearableDiaryError.invalid
    }
    let values = try decoder.container(keyedBy: CodingKeys.self)
    expiresAtMs = try values.decode(Int64.self, forKey: .expiresAtMs)
    remainingKcal = try values.decodeIfPresent(Int.self, forKey: .remainingKcal)
    // Only remainingKcal is nullable. An omitted gram amount stays unknown.
    if values.contains(.carbsGrams) { carbsGrams = try values.decode(Double.self, forKey: .carbsGrams) }
    else { carbsGrams = nil }
    if values.contains(.proteinGrams) { proteinGrams = try values.decode(Double.self, forKey: .proteinGrams) }
    else { proteinGrams = nil }
    if values.contains(.fatGrams) { fatGrams = try values.decode(Double.self, forKey: .fatGrams) }
    else { fatGrams = nil }
  }

  func validate(dayEndsAtMs: Int64) throws {
    guard expiresAtMs > 0, expiresAtMs <= dayEndsAtMs,
          remainingKcal != nil || carbsGrams != nil || proteinGrams != nil || fatGrams != nil,
          [carbsGrams, proteinGrams, fatGrams].compactMap({ $0 }).allSatisfy({ $0.isFinite && $0 >= 0 }) else {
      throw BILWearableDiaryError.invalid
    }
  }
}

private struct BILWearableDiaryCodingKey: CodingKey {
  let stringValue: String
  var intValue: Int? { nil }
  init?(stringValue: String) { self.stringValue = stringValue }
  init?(intValue: Int) { return nil }
}

// In-memory only: this type cannot be encoded into a native queue/store.
struct BILWearableDiaryLiveNutrition {
  private var value: BILWearableDiaryNutrition?
  private var scope: BILWearableDiaryTicket?
  var isEmpty: Bool { value == nil }
  init() {}

  mutating func clear() { value = nil; scope = nil }

  mutating func replace(from response: BILWearableDiaryResponse, ticket: BILWearableDiaryTicket?,
                        wasPending: Bool, foreground: Bool, at instant: Int64) {
    // A consumed ID can acknowledge a lost immediate reply, but cannot revive
    // an expired or older paid snapshot after background/re-pair/refresh.
    guard wasPending else { return }
    clear()
    guard foreground, ["paired", "ready"].contains(response.status), let nutrition = response.nutrition,
          let day = try? response.ticket(), day == ticket, day.contains(instant),
          instant < nutrition.expiresAtMs else { return }
    do { try nutrition.validate(dayEndsAtMs: day.dayEndsAtMs) } catch { return }
    value = nutrition
    scope = day
  }

  func visible(ticket: BILWearableDiaryTicket?, requiresDayRefresh: Bool, foreground: Bool,
               at instant: Int64) -> BILWearableDiaryNutrition? {
    guard foreground, !requiresDayRefresh, let scope, scope == ticket, scope.contains(instant),
          let value, instant < value.expiresAtMs else { return nil }
    return value
  }
}

struct BILWearableDiaryFoodOffer: Codable, Equatable {
  let name: String
  let quantity: Double
  let unit: String
  let caloriesKcal: Double?
  let offerTicket: String

  init(name: String, quantity: Double, unit: String, caloriesKcal: Double? = nil, offerTicket: String) {
    self.name = name
    self.quantity = quantity
    self.unit = unit
    self.caloriesKcal = caloriesKcal
    self.offerTicket = offerTicket
  }

  private enum CodingKeys: String, CodingKey, CaseIterable { case name, quantity, unit, caloriesKcal, offerTicket }

  init(from decoder: Decoder) throws {
    let all = try decoder.container(keyedBy: BILWearableDiaryCodingKey.self)
    guard Set(all.allKeys.map(\.stringValue)).isSubset(of: Set(CodingKeys.allCases.map(\.rawValue))) else {
      throw BILWearableDiaryError.invalid
    }
    let values = try decoder.container(keyedBy: CodingKeys.self)
    name = try values.decode(String.self, forKey: .name)
    quantity = try values.decode(Double.self, forKey: .quantity)
    unit = try values.decode(String.self, forKey: .unit)
    if values.contains(.caloriesKcal) { caloriesKcal = try values.decode(Double.self, forKey: .caloriesKcal) }
    else { caloriesKcal = nil }
    offerTicket = try values.decode(String.self, forKey: .offerTicket)
  }

  func validate() throws {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.unicodeScalars.count <= 100,
          quantity.isFinite, quantity > 0, quantity <= 100000,
          !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, unit.unicodeScalars.count <= 24,
          !offerTicket.isEmpty, offerTicket.unicodeScalars.count <= 512,
          caloriesKcal.map({ $0.isFinite && $0 >= 0 }) ?? true else { throw BILWearableDiaryError.invalid }
  }
}

struct BILWearableDiaryFamiliarFoods: Codable, Equatable {
  let expiresAtMs: Int64
  let items: [BILWearableDiaryFoodOffer]
  init(expiresAtMs: Int64, items: [BILWearableDiaryFoodOffer]) { self.expiresAtMs = expiresAtMs; self.items = items }
  private enum CodingKeys: String, CodingKey, CaseIterable { case expiresAtMs, items }

  init(from decoder: Decoder) throws {
    let all = try decoder.container(keyedBy: BILWearableDiaryCodingKey.self)
    guard Set(all.allKeys.map(\.stringValue)).isSubset(of: Set(CodingKeys.allCases.map(\.rawValue))) else {
      throw BILWearableDiaryError.invalid
    }
    let values = try decoder.container(keyedBy: CodingKeys.self)
    expiresAtMs = try values.decode(Int64.self, forKey: .expiresAtMs)
    items = try values.decode([BILWearableDiaryFoodOffer].self, forKey: .items)
  }

  func validate(dayEndsAtMs: Int64) throws {
    guard expiresAtMs > 0, expiresAtMs <= dayEndsAtMs, items.count <= 5 else { throw BILWearableDiaryError.invalid }
    for item in items { try item.validate() }
  }
}

// Foreground only and intentionally not Codable. Names/portions cannot enter
// the generic disk store; a persisted food command carries only offerTicket.
struct BILWearableDiaryLiveFamiliarFoods {
  private var value: BILWearableDiaryFamiliarFoods?
  private var scope: BILWearableDiaryTicket?
  var isEmpty: Bool { value == nil }
  init() {}
  mutating func clear() { value = nil; scope = nil }

  mutating func replace(from response: BILWearableDiaryResponse, ticket: BILWearableDiaryTicket?,
                        wasPending: Bool, foreground: Bool, at instant: Int64) {
    guard wasPending else { return }
    clear()
    guard foreground, ["paired", "ready"].contains(response.status), let foods = response.familiarFoods,
          let day = try? response.ticket(), day == ticket, day.contains(instant), instant < foods.expiresAtMs else { return }
    do { try foods.validate(dayEndsAtMs: day.dayEndsAtMs) } catch { return }
    value = foods
    scope = day
  }

  func visible(ticket: BILWearableDiaryTicket?, requiresDayRefresh: Bool, foreground: Bool,
               at instant: Int64) -> BILWearableDiaryFamiliarFoods? {
    guard foreground, !requiresDayRefresh, let scope, scope == ticket, scope.contains(instant),
          let value, instant < value.expiresAtMs else { return nil }
    return value
  }
}
