import Foundation

struct BILTodayWidgetSnapshot: Decodable {
    let version: Int
    let homeScreenExposureAcknowledged: Bool
    let localeTag: String
    let dayKey: String
    let generatedAtUtcMs: Int64
    let expiresAtUtcMs: Int64
    let remainingKcal: Int?
    let carbsGrams: Double?
    let proteinGrams: Double?
    let fatGrams: Double?
    let waterAmount: Double?
    let waterUnit: String?

    var generatedAt: Date { Date(timeIntervalSince1970: Double(generatedAtUtcMs) / 1_000) }
    var expiresAt: Date { Date(timeIntervalSince1970: Double(expiresAtUtcMs) / 1_000) }

    func isUsable(at time: Date) -> Bool {
        guard version == 1,
              homeScreenExposureAcknowledged,
              BILTodayWidgetLocale.canonicalTag(localeTag) != nil,
              dayKey.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              generatedAt <= time, time < expiresAt,
              expiresAt.timeIntervalSince(generatedAt) <= 15 * 60,
              remainingKcal.map({ abs(Double($0)) <= 100_000 }) ?? true,
              [carbsGrams, proteinGrams, fatGrams, waterAmount].compactMap({ $0 })
                  .allSatisfy({ $0.isFinite && (0...100_000).contains($0) }) else { return false }
        if waterAmount == nil { return waterUnit == nil }
        return waterUnit == "ml" || waterUnit == "fl_oz"
    }
}

enum BILTodayWidgetLocale {
    // Match BilLocaleRolloutManifest.releaseTargets25 exactly.
    static let supportedTags = [
        "ar", "en", "fr", "es", "tr", "de", "it", "pt-BR", "pt-PT",
        "ur", "fa", "hi", "id", "ms", "ja", "ko", "zh-Hans", "zh-Hant",
        "ru", "bn", "vi", "th", "pl", "nl", "uk",
    ]

    static func canonicalTag(_ raw: String) -> String? {
        guard raw.utf8.count <= 16 else { return nil }
        let normalized = normalize(raw)
        return supportedTags.first { $0.lowercased() == normalized }
    }

    static func isRightToLeft(_ tag: String) -> Bool {
        ["ar", "fa", "ur"].contains(tag)
    }

    static var systemTag: String {
        for raw in Locale.preferredLanguages + [Locale.current.identifier] {
            if let exact = canonicalTag(raw) { return exact }
            let parts = normalize(raw).split(separator: "-")
            guard let language = parts.first else { continue }
            switch language {
            case "zh":
                let traditionalRegion = parts.contains("tw") || parts.contains("hk") || parts.contains("mo")
                return parts.contains("hant") || (!parts.contains("hans") && traditionalRegion) ?
                    "zh-Hant" : "zh-Hans"
            case "pt":
                return parts.contains("br") ? "pt-BR" : "pt-PT"
            default:
                if let supported = canonicalTag(String(language)) { return supported }
            }
        }
        return "en"
    }

    private static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }
}

enum BILTodayWidgetStore {
    static let kind = "BILTodayWidget"
    private static let appGroup = "group.com.bilhealth.bodyintelligencelog.todaywidget"
    private static let allowedKeys: Set<String> = [
        "version", "homeScreenExposureAcknowledged", "localeTag", "dayKey",
        "generatedAtUtcMs", "expiresAtUtcMs", "remainingKcal", "carbsGrams",
        "proteinGrams", "fatGrams", "waterAmount", "waterUnit",
    ]

    private static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("TodayWidget", isDirectory: true)
    }

    static func readLocale() -> String? {
        guard let file = directory?.appendingPathComponent("locale-v1.txt"),
              let data = try? Data(contentsOf: file), data.count <= 16,
              let raw = String(data: data, encoding: .utf8) else { return nil }
        return BILTodayWidgetLocale.canonicalTag(raw)
    }

    static func preferredLocale(snapshot: BILTodayWidgetSnapshot? = nil) -> String {
        readLocale() ?? snapshot.flatMap { BILTodayWidgetLocale.canonicalTag($0.localeTag) } ??
            BILTodayWidgetLocale.systemTag
    }

    /// Returns nil for unsupported input, false for no change, or true after saving.
    static func setLocale(_ arguments: Any?) throws -> Bool? {
        guard let raw = arguments as? String,
              let tag = BILTodayWidgetLocale.canonicalTag(raw),
              let directory else { return nil }
        guard readLocale() != tag else { return false }
        try prepareDirectory(directory)
        try Data(tag.utf8).write(
            to: directory.appendingPathComponent("locale-v1.txt"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
        return true
    }

    static func read() -> BILTodayWidgetSnapshot? {
        guard let file = directory?.appendingPathComponent("today-v1.json"),
              let data = try? Data(contentsOf: file), data.count <= 4_096,
              let snapshot = try? JSONDecoder().decode(BILTodayWidgetSnapshot.self, from: data),
              snapshot.isUsable(at: Date()) else { return nil }
        return snapshot
    }

    static func publish(_ arguments: Any?) throws -> Bool {
        guard let directory else { return false }
        guard let fields = arguments as? [String: Any],
              Set(fields.keys).isSubset(of: allowedKeys),
              JSONSerialization.isValidJSONObject(fields),
              let data = try? JSONSerialization.data(withJSONObject: fields),
              data.count <= 4_096,
              let snapshot = try? JSONDecoder().decode(BILTodayWidgetSnapshot.self, from: data),
              snapshot.isUsable(at: Date()) else {
            _ = try clear()
            return false
        }
        try prepareDirectory(directory)
        try data.write(
            to: directory.appendingPathComponent("today-v1.json"),
            options: [.atomic, .completeFileProtection]
        )
        return true
    }

    private static func prepareDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var resourceURL = directory
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        try resourceURL.setResourceValues(resources)
    }

    static func clear() throws -> Bool {
        guard let file = directory?.appendingPathComponent("today-v1.json") else { return false }
        do {
            try FileManager.default.removeItem(at: file)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            // An absent snapshot has already been cleared.
        }
        return true
    }
}
