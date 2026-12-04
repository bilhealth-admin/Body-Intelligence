import Flutter
import HealthKit
import UIKit

/// Production HealthKit bridge. Core correctness is covered by contract tests;
/// device certification remains an external release gate because HealthKit is
/// unavailable in a host-only Flutter test process.
final class BILGlobalHealthBridge: NSObject, FlutterPlugin {
  // A first foreground import must not ask HealthKit for an account's entire
  // lifetime in one unbounded query. One year still preserves useful Apple
  // Watch history (sleep, workouts, heart rate and daily activity), while the
  // fair per-type page partition keeps each platform-channel reply bounded
  // enough for the Flutter main isolate to remain responsive. The existing per-type
  // HKQueryAnchor continues each page and later incremental refreshes without
  // restarting the backfill.
  private static let initialHistoryDays = 365
  private static let readPageLimit = 100
  private let store: HKHealthStore
  private let channelName: String
  private let healthQueryQueue = DispatchQueue(label: "com.bilhealth.apple-health.read")
  private let activeReadLock = NSLock()
  private var activeReadResult: FlutterResult?
  private var activeReadQueries: [HKQuery] = []
  private var activeLatestReadID: UUID?
  private var activeLatestReadResult: FlutterResult?
  private var activeLatestReadQueries: [HKQuery] = []
  private static let latestSleepSampleLimit = 1000
  private var backgroundObserver: NSObjectProtocol?

  init(store: HKHealthStore = HKHealthStore(), channelName: String = "bil/apple_health") {
    self.store = store
    self.channelName = channelName
    super.init()
    backgroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didEnterBackgroundNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      self?.cancelActiveReadChanges(
        message: "HealthKit reading stopped because the app entered the background."
      )
      self?.cancelLatestSignals()
    }
  }

  deinit {
    if let backgroundObserver {
      NotificationCenter.default.removeObserver(backgroundObserver)
    }
    _ = cancelActiveReadChanges(message: "HealthKit bridge was released.")
    cancelLatestSignals()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = BILGlobalHealthBridge()
    let channel = FlutterMethodChannel(name: instance.channelName, binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: channel)
#if DEBUG
    // Cloud-simulator evidence hook. It is compiled out of Release builds and
    // invokes the same production authorization path and reviewed read scope.
    if ProcessInfo.processInfo.arguments.contains("--bil-healthkit-capture") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
        instance.requestAuthorization(
          arguments: ["types": Self.supportedTypeNames, "write": false],
          result: { _ in }
        )
      }
    }
#endif
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "availability":
      result(["available": HKHealthStore.isHealthDataAvailable(), "platform": "healthkit"])
    case "permissions":
      result(permissionSnapshot(arguments: call.arguments))
    case "requestPermissions":
      requestAuthorization(arguments: call.arguments, result: result)
    case "authorizationRequestStatus":
      authorizationRequestStatus(arguments: call.arguments, result: result)
    case "enableBackgroundDelivery":
      // BIL v1 deliberately ships without the HealthKit background-delivery
      // entitlement. A foreground refresh remains available after explicit
      // authorization, and this handled response prevents a successful read
      // from ending in FlutterMethodNotImplemented.
      result(["enabled": false, "contract": "foreground-refresh-only"])
    case "revokeAccess":
      // HealthKit access is withdrawn by the user in system Settings.
      result(["revoked": false, "requiresSystemSettings": true, "platform": "healthkit"])
    case "openSettings":
      guard let url = URL(string: UIApplication.openSettingsURLString) else {
        result(FlutterError(code: "settings_unavailable", message: nil, details: nil)); return
      }
      UIApplication.shared.open(url, options: [:]) { opened in
        result(opened ? nil : FlutterError(code: "settings_unavailable", message: nil, details: nil))
      }
    case "readChanges":
      readChanges(arguments: call.arguments, result: result)
    case "cancelReadChanges":
      result([
        "cancelled": cancelActiveReadChanges(
          message: "HealthKit reading was cancelled by BIL."
        ),
      ])
    case "readDailyTotals":
      readDailyTotals(arguments: call.arguments, result: result)
    case "readLatestSignals":
      readLatestSignals(arguments: call.arguments, result: result)
    case "cancelLatestSignals":
      cancelLatestSignals()
      result(nil)
    case "ownedWeightWriteAuthorized":
      result(authorizedBodyMassType() != nil)
    case "writeOwnedWeight":
      writeOwnedWeight(arguments: call.arguments, result: result)
    case "deleteOwnedWeight":
      deleteOwnedWeight(arguments: call.arguments, result: result)
    case "requestOwnedWaterWrite":
      requestOwnedWaterWrite(result: result)
    case "ownedWaterWriteAuthorized":
      result(authorizedQuantityType(.dietaryWater) != nil)
    case "writeOwnedWater":
      writeOwnedWater(arguments: call.arguments, result: result)
    case "deleteOwnedWater":
      deleteOwnedWater(arguments: call.arguments, result: result)
    case "write":
      write(arguments: call.arguments, result: result)
    case "delete":
      delete(arguments: call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func permissionSnapshot(arguments: Any?) -> [String: Bool] {
    let args = arguments as? [String: Any]
    let requested = (args?["types"] as? [String]) ?? Self.supportedTypeNames
    var output: [String: Bool] = [:]
    for name in requested {
      guard sampleType(name) != nil else { output[name] = false; continue }
      // HealthKit hides read authorization. sharingDenied describes WRITE
      // access and cannot be used to suppress a permitted read. This flag
      // means queryable type, not that the user granted read permission;
      // HealthKit still filters results and Dart requires explicit consent.
      output[name] = true
    }
    return output
  }

  private func authorizationRequestStatus(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(error("unavailable", "HealthKit is unavailable on this device.")); return
    }
    let args = arguments as? [String: Any]
    let names = Set((args?["types"] as? [String]) ?? Self.supportedTypeNames)
    let readTypes = Set(names.compactMap(sampleType))
    // This API reports whether a sheet is needed, never the user's read grants.
    store.getRequestStatusForAuthorization(toShare: [], read: readTypes) { status, failure in
      DispatchQueue.main.async {
        if let failure {
          result(self.error("authorization_status_failed", failure.localizedDescription)); return
        }
        switch status {
        case .shouldRequest: result("shouldRequest")
        case .unnecessary: result("unnecessary")
        case .unknown: result("unknown")
        @unknown default: result("unknown")
        }
      }
    }
  }

  private func requestAuthorization(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(error("unavailable", "HealthKit is unavailable on this device.")); return
    }
    let args = arguments as? [String: Any]
    let names = Set((args?["types"] as? [String]) ?? Self.supportedTypeNames)
    let writeRequested = (args?["write"] as? Bool) == true
    let requestedTypes = Set(names.compactMap(sampleType))
    let readTypes: Set<HKObjectType> = writeRequested ? [] : Set(requestedTypes.map { $0 as HKObjectType })
    let writeTypes: Set<HKSampleType> = writeRequested ? requestedTypes.filter(canWrite) : []
    store.requestAuthorization(toShare: writeTypes, read: readTypes) { success, failure in
      DispatchQueue.main.async {
        if let failure { result(self.error("authorization_failed", failure.localizedDescription)) }
        else if !success { result(self.error("authorization_incomplete", "Health authorization did not complete.")) }
        else { result(["requestCompleted": true, "readStatus": "indeterminate"]) }
      }
    }
  }

  private func readChanges(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(error("unavailable", "HealthKit is unavailable on this device.")); return
    }
    guard beginActiveRead(result: result) else {
      result(error("read_in_progress", "A HealthKit read is already in progress.")); return
    }
    let args = arguments as? [String: Any]
    let names = ((args?["types"] as? [String]) ?? Self.supportedTypeNames)
      .filter { sampleType($0) != nil }
      .sorted()
    let perTypePageLimit = max(1, Self.readPageLimit / max(1, names.count))
    let asOf = ISO8601DateFormatter().date(from: args?["asOf"] as? String ?? "") ?? Date()
    let anchors = decodeAnchors(args?["anchor"] as? String)
    let historyStart = asOf.addingTimeInterval(
      -TimeInterval(Self.initialHistoryDays * 24 * 60 * 60)
    )
    guard !names.isEmpty else {
      completeActiveRead([
        "records": [], "deletedIds": [], "nextAnchor": encodeAnchors(anchors), "hasMore": false,
      ])
      return
    }

    // HealthKit executes every query asynchronously. Run one bounded query at
    // a time rather than creating a burst of all supported types, and keep the
    // response assembly off the main thread. The persisted anchor makes later
    // explicit syncs continue exactly where this page stopped.
    healthQueryQueue.async { [weak self] in
      guard let self else { return }
      var nextIndex = 0
      var records: [[String: Any]] = []
      var deleted: [String] = []
      var nextAnchors = anchors
      var pageHasMore = false

      func executeNext() {
        guard self.isActiveRead else { return }
        // Flutter's standard codec encodes the result on the main thread.
        // Give every requested signal a fair slice of the bounded page so an
        // early high-volume type cannot starve sleep or later signal types.
        guard nextIndex < names.count else {
          self.completeActiveRead([
            "records": records,
            "deletedIds": deleted,
            "nextAnchor": self.encodeAnchors(nextAnchors),
            "hasMore": pageHasMore,
          ])
          return
        }

        let name = names[nextIndex]
        nextIndex += 1
        guard let type = self.sampleType(name) else {
          executeNext()
          return
        }
        let predicate = HKQuery.predicateForSamples(
          withStart: historyStart,
          end: asOf,
          options: []
        )
        let query = HKAnchoredObjectQuery(
          type: type,
          predicate: predicate,
          anchor: anchors[name],
          limit: perTypePageLimit
        ) { [weak self] query, samples, deletedObjects, newAnchor, queryError in
          guard let self else { return }
          self.healthQueryQueue.async {
            self.removeActiveReadQuery(query)
            guard self.isActiveRead else { return }
            if let queryError {
              self.completeActiveRead(
                self.error("query_failed", queryError.localizedDescription)
              )
              return
            }
            let typeResultCount = (samples?.count ?? 0) + (deletedObjects?.count ?? 0)
            records.append(
              contentsOf: (samples ?? []).compactMap {
                self.serialize(sample: $0, logicalType: name)
              }
            )
            deleted.append(contentsOf: (deletedObjects ?? []).map { $0.uuid.uuidString })
            if typeResultCount >= perTypePageLimit {
              pageHasMore = true
            }
            if let newAnchor { nextAnchors[name] = newAnchor }
            executeNext()
          }
        }
        guard self.registerActiveReadQuery(query) else { return }
        self.store.execute(query)
      }

      executeNext()
    }
  }

  private var isActiveRead: Bool {
    activeReadLock.lock(); defer { activeReadLock.unlock() }
    return activeReadResult != nil
  }

  private func beginActiveRead(result: @escaping FlutterResult) -> Bool {
    activeReadLock.lock(); defer { activeReadLock.unlock() }
    guard activeReadResult == nil else { return false }
    activeReadResult = result
    activeReadQueries.removeAll(keepingCapacity: true)
    return true
  }

  private func registerActiveReadQuery(_ query: HKQuery) -> Bool {
    activeReadLock.lock(); defer { activeReadLock.unlock() }
    guard activeReadResult != nil else { return false }
    activeReadQueries.append(query)
    return true
  }

  private func removeActiveReadQuery(_ query: HKQuery) {
    activeReadLock.lock(); defer { activeReadLock.unlock() }
    activeReadQueries.removeAll { $0 === query }
  }

  private func completeActiveRead(_ value: Any?) {
    let callback: FlutterResult?
    activeReadLock.lock()
    callback = activeReadResult
    activeReadResult = nil
    activeReadQueries.removeAll(keepingCapacity: true)
    activeReadLock.unlock()
    guard let callback else { return }
    DispatchQueue.main.async { callback(value) }
  }

  @discardableResult
  private func cancelActiveReadChanges(message: String) -> Bool {
    let callback: FlutterResult?
    let queries: [HKQuery]
    activeReadLock.lock()
    callback = activeReadResult
    queries = activeReadQueries
    activeReadResult = nil
    activeReadQueries.removeAll(keepingCapacity: true)
    activeReadLock.unlock()
    guard let callback else { return false }
    for query in queries { store.stop(query) }
    DispatchQueue.main.async {
      callback(self.error("read_cancelled", message))
    }
    return true
  }

  /// Recent measurements must not wait behind the year-long anchored backfill.
  /// This foreground-only snapshot never changes that import's anchors. Sleep
  /// returns every measured stage in the recent window, or fails as a whole if
  /// its bounded result would truncate a night; Dart merges overlapping stages.
  private func readLatestSignals(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(error("unavailable", "HealthKit is unavailable on this device.")); return
    }
    guard UIApplication.shared.applicationState != .background else {
      result(error("read_cancelled", "HealthKit foreground reading is suspended.")); return
    }
    activeReadLock.lock()
    guard activeLatestReadID == nil else {
      activeReadLock.unlock()
      result(error("read_in_progress", "A recent HealthKit read is already in progress.")); return
    }
    let readID = UUID()
    activeLatestReadID = readID
    activeLatestReadResult = result
    activeLatestReadQueries = []
    activeReadLock.unlock()

    let args = arguments as? [String: Any]
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let asOf = formatter.date(from: args?["asOf"] as? String ?? "") ?? Date()
    guard let sleepWindowStart = Self.recentSleepWindowStart(asOf: asOf) else {
      completeLatestRead(readID, value: error("invalid_date", "Could not resolve the recent sleep window."))
      return
    }
    healthQueryQueue.async { [weak self] in
      guard let self else { return }
      let names = ["heartRate", "restingHeartRate", "sleep"]
      var index = 0
      var records: [[String: Any]] = []

      func executeNext() {
        guard self.isLatestReadActive(readID) else { return }
        guard index < names.count else {
          self.completeLatestRead(readID, value: records)
          return
        }
        let name = names[index]
        index += 1
        guard let type = self.sampleType(name) else {
          executeNext(); return
        }
        let isSleep = name == "sleep"
        let windowStart = isSleep ? sleepWindowStart : asOf.addingTimeInterval(-30 * 60)
        let dateOptions: HKQueryOptions = isSleep ? [.strictEndDate] : [.strictStartDate, .strictEndDate]
        let datePredicate = HKQuery.predicateForSamples(
          withStart: windowStart, end: asOf, options: dateOptions
        )
        // Exclude BIL before applying the result limit: own-app rows remain
        // readable even without external read grants and cannot prove a link.
        let externalSource = NSCompoundPredicate(notPredicateWithSubpredicate:
          HKQuery.predicateForObjects(from: HKSource.default())
        )
        var predicates = [datePredicate, externalSource]
        if isSleep {
          let values: [Int]
          if #available(iOS 16.0, *) {
            values = [
              HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
              HKCategoryValueSleepAnalysis.asleepCore.rawValue,
              HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
              HKCategoryValueSleepAnalysis.asleepREM.rawValue,
            ]
          } else {
            values = [HKCategoryValueSleepAnalysis.asleep.rawValue]
          }
          predicates.append(NSCompoundPredicate(orPredicateWithSubpredicates:
            values.map { HKQuery.predicateForCategorySamples(with: .equalTo, value: $0) }
          ))
        }
        let query = HKSampleQuery(
          sampleType: type,
          predicate: NSCompoundPredicate(andPredicateWithSubpredicates: predicates),
          limit: isSleep ? Self.latestSleepSampleLimit + 1 : 1,
          sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
        ) { [weak self] _, samples, failure in
          guard let self else { return }
          self.healthQueryQueue.async {
            guard self.isLatestReadActive(readID) else { return }
            if let failure {
              self.completeLatestRead(readID, value: self.error("latest_query_failed", failure.localizedDescription))
              return
            }
            if isSleep && (samples?.count ?? 0) > Self.latestSleepSampleLimit {
              self.completeLatestRead(readID, value: self.error(
                "latest_sleep_limit_exceeded", "The recent sleep snapshot exceeded its safe sample limit."
              ))
              return
            }
            records.append(contentsOf: (samples ?? []).compactMap { sample -> [String: Any]? in
              guard var row = self.serialize(sample: sample, logicalType: name) else { return nil }
              if isSleep {
                // The overlap predicate also matches an interval ending exactly
                // at the lower bound; that belongs to the preceding night.
                guard sample.endDate > sleepWindowStart else { return nil }
                var attributes = row["attributes"] as? [String: Any] ?? [:]
                attributes["latestSleepWindowStart"] = formatter.string(from: sleepWindowStart)
                row["attributes"] = attributes
              }
              return row
            })
            executeNext()
          }
        }
        self.activeReadLock.lock()
        let active = self.activeLatestReadID == readID
        if active { self.activeLatestReadQueries.append(query) }
        // Register and execute under the same lock, so background cancellation
        // cannot stop a registered query before it has actually been started.
        if active { self.store.execute(query) }
        self.activeReadLock.unlock()
      }
      executeNext()
    }
  }

  private static func recentSleepWindowStart(asOf: Date) -> Date? {
    let calendar = Calendar.current
    let cutoff = asOf.addingTimeInterval(-72 * 60 * 60)
    guard let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: cutoff) else {
      return nil
    }
    return noon > cutoff ? calendar.date(byAdding: .day, value: -1, to: noon) : noon
  }

  private func isLatestReadActive(_ readID: UUID) -> Bool {
    activeReadLock.lock(); defer { activeReadLock.unlock() }
    return activeLatestReadID == readID
  }

  private func completeLatestRead(_ readID: UUID, value: Any?) {
    activeReadLock.lock()
    guard activeLatestReadID == readID else { activeReadLock.unlock(); return }
    let callback = activeLatestReadResult
    activeLatestReadID = nil
    activeLatestReadResult = nil
    activeLatestReadQueries = []
    activeReadLock.unlock()
    if let callback { DispatchQueue.main.async { callback(value) } }
  }

  private func cancelLatestSignals() {
    activeReadLock.lock()
    let callback = activeLatestReadResult
    let queries = activeLatestReadQueries
    activeLatestReadID = nil
    activeLatestReadResult = nil
    activeLatestReadQueries = []
    activeReadLock.unlock()
    for query in queries { store.stop(query) }
    if let callback {
      DispatchQueue.main.async {
        callback(self.error("read_cancelled", "Recent HealthKit reading was cancelled."))
      }
    }
  }

  /// One-shot statistics, not an observer/background query. HealthKit merges
  /// overlapping sources; adding raw iPhone/Watch samples would count twice.
  private func readDailyTotals(arguments: Any?, result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(error("unavailable", "HealthKit is unavailable on this device.")); return
    }
    let args = arguments as? [String: Any]
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let asOf = formatter.date(from: args?["asOf"] as? String ?? "") ?? Date()
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: asOf)
    guard let start = calendar.date(byAdding: .day, value: -29, to: today) else {
      result(error("invalid_date", "Could not resolve calendar days.")); return
    }
    let group = DispatchGroup()
    let lock = NSLock()
    var records = [[String: Any]]()
    var firstError: Error?
    for (name, unitName) in [("steps", "count"), ("distance", "m"), ("activeEnergy", "kcal")] {
      guard let type = sampleType(name) as? HKQuantityType,
            let unit = preferredUnit(name) else { continue }
      group.enter()
      let query = HKStatisticsCollectionQuery(
        quantityType: type,
        quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: asOf, options: []),
        options: .cumulativeSum,
        anchorDate: today,
        intervalComponents: DateComponents(day: 1)
      )
      query.initialResultsHandler = { _, collection, failure in
        defer { group.leave() }
        lock.lock(); defer { lock.unlock() }
        if let failure { firstError = firstError ?? failure; return }
        collection?.enumerateStatistics(from: start, to: asOf) { statistics, _ in
          guard let quantity = statistics.sumQuantity() else { return }
          let value = quantity.doubleValue(for: unit)
          guard value.isFinite, value >= 0 else { return }
          let observedAt = min(statistics.endDate.addingTimeInterval(-0.001), asOf)
          records.append([
            "id": "daily:\(name):\(formatter.string(from: statistics.startDate))",
            "type": name, "value": value, "unit": unitName,
            "observedAt": formatter.string(from: observedAt),
            "sourceId": "healthkit.statistics", "confidence": 1.0,
            "timeZoneId": calendar.timeZone.identifier,
            "attributes": [
              "aggregation": "native_daily",
              "sources": (statistics.sources ?? []).map { $0.bundleIdentifier }.sorted(),
            ],
          ])
        }
      }
      store.execute(query)
    }
    group.notify(queue: .main) {
      if let firstError { result(self.error("daily_totals_failed", firstError.localizedDescription)); return }
      result(records)
    }
  }

  private func authorizedBodyMassType() -> HKQuantityType? {
    authorizedQuantityType(.bodyMass)
  }

  private func authorizedQuantityType(_ identifier: HKQuantityTypeIdentifier) -> HKQuantityType? {
    guard HKHealthStore.isHealthDataAvailable(),
          let type = HKObjectType.quantityType(forIdentifier: identifier),
          store.authorizationStatus(for: type) == .sharingAuthorized else { return nil }
    return type
  }

  private func ownedQuantityIdentifier(_ arguments: [String: Any], kind: String) -> String? {
    let prefix = "com.bilhealth.\(kind).v1."
    guard let id = arguments["recordId"] as? String, id.hasPrefix(prefix) else { return nil }
    let digest = id.dropFirst(prefix.count)
    guard digest.utf8.count == 64,
          digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
      return nil
    }
    return id
  }

  private func writeOwnedWeight(arguments: Any?, result: @escaping FlutterResult) {
    guard let type = authorizedBodyMassType() else { result(false); return }
    guard let args = arguments as? [String: Any],
          let kilograms = args["kilograms"] as? Double, kilograms.isFinite,
          (20...500).contains(kilograms) else {
      result(error("invalid_weight_payload", "The weight payload is invalid.")); return
    }
    writeOwnedQuantity(args, kind: "weight", type: type,
                       unit: HKUnit.gramUnit(with: .kilo), value: kilograms, result: result)
  }

  private func requestOwnedWaterWrite(result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable(),
          let type = HKObjectType.quantityType(forIdentifier: .dietaryWater) else {
      result(false); return
    }
    store.requestAuthorization(toShare: [type], read: []) { completed, _ in
      DispatchQueue.main.async {
        result(completed && self.authorizedQuantityType(.dietaryWater) != nil)
      }
    }
  }

  private func writeOwnedWater(arguments: Any?, result: @escaping FlutterResult) {
    guard let type = authorizedQuantityType(.dietaryWater) else { result(false); return }
    guard let args = arguments as? [String: Any],
          let milliliters = args["amountMl"] as? Int, (1...5000).contains(milliliters) else {
      result(error("invalid_water_payload", "The water payload is invalid.")); return
    }
    writeOwnedQuantity(args, kind: "water", type: type,
                       unit: HKUnit.literUnit(with: .milli), value: Double(milliliters), result: result)
  }

  private func writeOwnedQuantity(
    _ args: [String: Any], kind: String, type: HKQuantityType, unit: HKUnit, value: Double,
    result: @escaping FlutterResult
  ) {
    guard let id = ownedQuantityIdentifier(args, kind: kind),
          let version = args["version"] as? Int, version > 0,
          let milliseconds = args["observedAtMs"] as? Int64, milliseconds > 0 else {
      result(error("invalid_\(kind)_payload", "The sample payload is invalid.")); return
    }
    let observedAt = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
    let sample = HKQuantitySample(
      type: type,
      quantity: HKQuantity(unit: unit, doubleValue: value),
      start: observedAt,
      end: observedAt,
      metadata: [
        HKMetadataKeySyncIdentifier: id,
        HKMetadataKeySyncVersion: NSNumber(value: version),
        HKMetadataKeyWasUserEntered: true,
      ]
    )
    store.save(sample) { success, _ in
      DispatchQueue.main.async {
        if success { result(true); return }
        guard self.store.authorizationStatus(for: type) == .sharingAuthorized else {
          result(false); return
        }
        // An app interrupted before recording a receipt can replay the same
        // write. Accept an identical sample already stored by this source.
        let query = HKSampleQuery(
          sampleType: type,
          predicate: self.ownedQuantityPredicate(id),
          limit: 1,
          sortDescriptors: nil
        ) { _, samples, failure in
          let existing = samples?.first as? HKQuantitySample
          let recorded = existing?.metadata?[HKMetadataKeySyncVersion] as? NSNumber
          let alreadySaved = failure == nil && existing.map {
            recorded?.intValue == version &&
              abs($0.quantity.doubleValue(for: unit) - value) < 0.000001 &&
              abs($0.startDate.timeIntervalSince(observedAt)) < 0.001
          } == true
          DispatchQueue.main.async { result(alreadySaved) }
        }
        self.store.execute(query)
      }
    }
  }

  private func ownedQuantityPredicate(_ id: String) -> NSPredicate {
    NSCompoundPredicate(andPredicateWithSubpredicates: [
      HKQuery.predicateForObjects(from: HKSource.default()),
      HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [id]),
    ])
  }

  private func deleteOwnedWeight(arguments: Any?, result: @escaping FlutterResult) {
    guard let type = authorizedBodyMassType() else { result(false); return }
    deleteOwnedQuantity(arguments, kind: "weight", type: type, result: result)
  }

  private func deleteOwnedWater(arguments: Any?, result: @escaping FlutterResult) {
    guard let type = authorizedQuantityType(.dietaryWater) else { result(false); return }
    deleteOwnedQuantity(arguments, kind: "water", type: type, result: result)
  }

  private func deleteOwnedQuantity(
    _ arguments: Any?, kind: String, type: HKQuantityType, result: @escaping FlutterResult
  ) {
    guard let args = arguments as? [String: Any],
          let id = ownedQuantityIdentifier(args, kind: kind) else {
      result(error("invalid_\(kind)_payload", "The sample payload is invalid.")); return
    }
    // HealthKit enforces the write source independently. This never queries
    // other record types or attempts deletion of samples from other sources.
    store.deleteObjects(of: type, predicate: ownedQuantityPredicate(id)) { success, _, _ in
      DispatchQueue.main.async { result(success) }
    }
  }

  private func write(arguments: Any?, result: @escaping FlutterResult) {
    let args = arguments as? [String: Any]
    let rows = (args?["signals"] as? [[String: Any]]) ?? []
    var samples: [HKSample] = []
    do {
      for row in rows { if let sample = try makeSample(row) { samples.append(sample) } }
    } catch { result(self.error("invalid_write_payload", error.localizedDescription)); return }
    guard !samples.isEmpty else { result(["written": 0]); return }
    store.save(samples) { success, failure in
      DispatchQueue.main.async {
        if let failure { result(self.error("write_failed", failure.localizedDescription)) }
        else { result(["written": success ? samples.count : 0]) }
      }
    }
  }

  private func delete(arguments: Any?, result: @escaping FlutterResult) {
    let ids = Set(((arguments as? [String: Any])?["recordIds"] as? [String] ?? []).compactMap(UUID.init(uuidString:)))
    guard !ids.isEmpty else { result(["deleted": 0]); return }
    let group = DispatchGroup(); let lock = NSLock(); var deletedCount = 0; var firstError: Error?
    for name in Self.supportedTypeNames {
      guard let type = sampleType(name) else { continue }
      group.enter()
      let query = HKSampleQuery(sampleType: type, predicate: HKQuery.predicateForObjects(with: ids), limit: HKObjectQueryNoLimit, sortDescriptors: nil) {
        [weak self] _, samples, queryError in
        guard let self else { group.leave(); return }
        if let queryError { lock.lock(); firstError = firstError ?? queryError; lock.unlock(); group.leave(); return }
        self.store.delete(samples ?? []) { success, deleteError in
          lock.lock()
          if let deleteError { firstError = firstError ?? deleteError }
          else if success { deletedCount += samples?.count ?? 0 }
          lock.unlock(); group.leave()
        }
      }
      store.execute(query)
    }
    group.notify(queue: .main) {
      if let firstError { result(self.error("delete_failed", firstError.localizedDescription)) }
      else { result(["deleted": deletedCount]) }
    }
  }

  private func serialize(sample: HKSample, logicalType: String) -> [String: Any]? {
    let source = sample.sourceRevision.source
    // HealthKit always lets an app read samples that app wrote itself. Those
    // rows are not proof that Apple Health/Watch read access is connected and
    // importing them again would create an echo loop in the local timeline.
    if source.bundleIdentifier == Bundle.main.bundleIdentifier { return nil }
    var value = 1.0; var unit = "count"
    if let quantity = sample as? HKQuantitySample, let preferred = preferredUnit(logicalType) {
      value = quantity.quantity.doubleValue(for: preferred); unit = unitName(logicalType)
    } else if let workout = sample as? HKWorkout {
      value = workout.duration; unit = "s"
    } else if sample is HKCategorySample, logicalType == "sleep" {
      value = sample.endDate.timeIntervalSince(sample.startDate) / 3600.0
      unit = "h"
    }
    var attributes: [String: Any] = [:]
    let rawDeviceName = sample.device?.name
    let deviceModel = sample.device?.model
    let deviceManufacturer = sample.device?.manufacturer
    let sourceName = source.name
    let sourceProductType = sample.sourceRevision.productType
    if let rawDeviceName { attributes["deviceName"] = rawDeviceName }
    if let deviceModel { attributes["deviceModel"] = deviceModel }
    if let deviceManufacturer { attributes["deviceManufacturer"] = deviceManufacturer }
    if !sourceName.isEmpty { attributes["sourceName"] = sourceName }
    if let sourceProductType, !sourceProductType.isEmpty {
      attributes["sourceProductType"] = sourceProductType
    }
    let normalizedDevice = [rawDeviceName, deviceModel, deviceManufacturer]
      .compactMap { $0?.lowercased() }
      .joined(separator: " ")
    // HealthKit can omit HKDevice for Apple Watch activity samples. The source
    // revision's product type is still explicit device evidence (for example,
    // Watch6,2), so keep that provenance rather than dropping valid steps.
    let normalizedSourceName = sourceName.lowercased()
    let normalizedProductType = sourceProductType?.lowercased() ?? ""
    if normalizedDevice.contains("apple watch") ||
       (normalizedDevice.contains("apple") && normalizedDevice.contains("watch")) ||
       normalizedSourceName.contains("apple watch") ||
       normalizedProductType.hasPrefix("watch") {
      attributes["wearableKind"] = "apple_watch"
    }
    if let sleep = sample as? HKCategorySample, logicalType == "sleep" {
      attributes["sleepStage"] = sleepStage(sleep.value)
      attributes["endedAt"] = ISO8601DateFormatter().string(from: sleep.endDate)
    }
    let deviceName: Any
    if let rawDeviceName {
      deviceName = rawDeviceName
    } else {
      deviceName = NSNull()
    }
    return [
      "id": sample.uuid.uuidString,
      "type": logicalType,
      "value": value,
      "unit": unit,
      "observedAt": ISO8601DateFormatter().string(from: sample.startDate),
      "sourceId": source.bundleIdentifier,
      // HealthKit does not guarantee a device for every sample (for example,
      // manually entered weight or imported sleep).  Never bridge a Swift
      // Optional as `Any`: Flutter's standard codec cannot serialize
      // `Optional.none` and would terminate the process before Dart receives
      // the remaining records.  NSNull is decoded as Dart null safely.
      "deviceId": deviceName,
      "confidence": 1.0,
      "timeZoneId": sample.metadata?[HKMetadataKeyTimeZone] as? String ?? TimeZone.current.identifier,
      "deleted": false,
      "attributes": attributes,
    ]
  }

  private func makeSample(_ row: [String: Any]) throws -> HKSample? {
    guard let name = row["key"] as? String, let type = sampleType(name), canWrite(type),
          let value = row["canonicalValue"] as? NSNumber, let unit = preferredUnit(name) else { return nil }
    let observedAt = ISO8601DateFormatter().date(from: row["observedAt"] as? String ?? "") ?? Date()
    guard let quantityType = type as? HKQuantityType else { return nil }
    return HKQuantitySample(type: quantityType, quantity: HKQuantity(unit: unit, doubleValue: value.doubleValue), start: observedAt, end: observedAt)
  }

  private func sampleType(_ name: String) -> HKSampleType? {
    switch name {
    case "steps": return HKObjectType.quantityType(forIdentifier: .stepCount)
    case "distance": return HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)
    case "activeEnergy": return HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)
    case "workout": return HKObjectType.workoutType()
    case "sleep": return HKObjectType.categoryType(forIdentifier: .sleepAnalysis)
    case "weight": return HKObjectType.quantityType(forIdentifier: .bodyMass)
    case "bodyFat": return HKObjectType.quantityType(forIdentifier: .bodyFatPercentage)
    case "leanMass": return HKObjectType.quantityType(forIdentifier: .leanBodyMass)
    case "heartRate": return HKObjectType.quantityType(forIdentifier: .heartRate)
    case "restingHeartRate": return HKObjectType.quantityType(forIdentifier: .restingHeartRate)
    case "hrv": return HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN)
    case "water": return HKObjectType.quantityType(forIdentifier: .dietaryWater)
    case "nutrition": return HKObjectType.quantityType(forIdentifier: .dietaryEnergyConsumed)
    case "nutritionProtein": return HKObjectType.quantityType(forIdentifier: .dietaryProtein)
    case "nutritionCarbohydrates": return HKObjectType.quantityType(forIdentifier: .dietaryCarbohydrates)
    case "nutritionFat": return HKObjectType.quantityType(forIdentifier: .dietaryFatTotal)
    case "nutritionFiber": return HKObjectType.quantityType(forIdentifier: .dietaryFiber)
    case "nutritionSugar": return HKObjectType.quantityType(forIdentifier: .dietarySugar)
    case "nutritionSodium": return HKObjectType.quantityType(forIdentifier: .dietarySodium)
    case "nutritionPotassium": return HKObjectType.quantityType(forIdentifier: .dietaryPotassium)
    default: return nil
    }
  }

  private func preferredUnit(_ name: String) -> HKUnit? {
    switch name {
    case "steps": return .count()
    case "distance": return .meter()
    case "activeEnergy", "nutrition": return .kilocalorie()
    case "nutritionProtein", "nutritionCarbohydrates", "nutritionFat", "nutritionFiber", "nutritionSugar": return .gram()
    case "nutritionSodium", "nutritionPotassium": return .gramUnit(with: .milli)
    case "weight", "leanMass": return .gramUnit(with: .kilo)
    case "bodyFat": return .percent()
    case "heartRate", "restingHeartRate": return HKUnit.count().unitDivided(by: .minute())
    case "hrv": return .secondUnit(with: .milli)
    case "water": return .literUnit(with: .milli)
    default: return nil
    }
  }

  private func unitName(_ name: String) -> String {
    switch name {
    case "distance": return "m"
    case "activeEnergy", "nutrition": return "kcal"
    case "nutritionProtein", "nutritionCarbohydrates", "nutritionFat", "nutritionFiber", "nutritionSugar": return "g"
    case "nutritionSodium", "nutritionPotassium": return "mg"
    case "weight", "leanMass": return "kg"
    case "bodyFat": return "%"
    case "heartRate", "restingHeartRate": return "count/min"
    case "hrv": return "ms"
    case "water": return "mL"
    default: return "count"
    }
  }

  private func canWrite(_ type: HKSampleType) -> Bool {
    type == HKObjectType.quantityType(forIdentifier: .bodyMass)
  }

  private func sleepStage(_ rawValue: Int) -> String {
    if #available(iOS 16.0, *) {
      switch rawValue {
      case HKCategoryValueSleepAnalysis.awake.rawValue: return "awake"
      case HKCategoryValueSleepAnalysis.asleepREM.rawValue: return "rem"
      case HKCategoryValueSleepAnalysis.asleepCore.rawValue: return "core"
      case HKCategoryValueSleepAnalysis.asleepDeep.rawValue: return "deep"
      case HKCategoryValueSleepAnalysis.inBed.rawValue: return "inBed"
      case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue: return "asleepUnspecified"
      default: return "unknown"
      }
    }
    return rawValue == HKCategoryValueSleepAnalysis.inBed.rawValue ? "inBed" : "asleepUnspecified"
  }

  private func encodeAnchors(_ anchors: [String: HKQueryAnchor]) -> String? {
    var encoded: [String: String] = [:]
    for (name, anchor) in anchors {
      if let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) { encoded[name] = data.base64EncodedString() }
    }
    guard let data = try? JSONSerialization.data(withJSONObject: encoded) else { return nil }
    return data.base64EncodedString()
  }

  private func decodeAnchors(_ raw: String?) -> [String: HKQueryAnchor] {
    guard let raw, let data = Data(base64Encoded: raw),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
    var output: [String: HKQueryAnchor] = [:]
    for (name, value) in json {
      guard let archive = Data(base64Encoded: value),
            let anchor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: archive) else { continue }
      output[name] = anchor
    }
    return output
  }

  private func error(_ code: String, _ message: String) -> FlutterError { FlutterError(code: code, message: message, details: ["bridge": channelName]) }

  static let supportedTypeNames = [
    "steps", "distance", "activeEnergy", "workout", "sleep", "weight",
    "bodyFat", "leanMass", "heartRate", "restingHeartRate", "hrv",
    "water", "nutrition", "nutritionProtein",
    "nutritionCarbohydrates", "nutritionFat", "nutritionFiber",
    "nutritionSugar", "nutritionSodium", "nutritionPotassium"
  ]
}
