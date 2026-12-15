import Foundation

/// App Group 共享存储（App 写入，Widget/Intent 只读快照）
enum SharedStore: Sendable {
    static let appGroupID = "group.com.cook.qingke"
    static let snapshotFileName = "snapshot.json"
    private static let configKey = "qingke.semesterConfig.v1"
    private static let sampleKey = "qingke.sampleSeeded.v1"

    static var userDefaults: UserDefaults { UserDefaults(suiteName: appGroupID) ?? .standard }
    static var isAppGroupAvailable: Bool { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil }
    static var containerDirectoryURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }
    static var snapshotURL: URL { containerDirectoryURL.appendingPathComponent(snapshotFileName) }

    static var hasSeededSample: Bool {
        get { userDefaults.bool(forKey: sampleKey) }
        set { userDefaults.set(newValue, forKey: sampleKey) }
    }

    private static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
    private static var encoder: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601; return e }

    static func loadConfig() -> SemesterConfig {
        guard let data = userDefaults.data(forKey: configKey) else { return SemesterConfig() }
        return (try? decoder.decode(SemesterConfig.self, from: data)) ?? SemesterConfig()
    }
    static func saveConfig(_ config: SemesterConfig) {
        if let data = try? encoder.encode(config) { userDefaults.set(data, forKey: configKey) }
    }
    static func loadSnapshot() -> ScheduleSnapshot {
        guard let data = try? Data(contentsOf: snapshotURL),
              let snap = try? decoder.decode(ScheduleSnapshot.self, from: data) else {
            return ScheduleSnapshot(config: loadConfig(), courses: [])
        }
        return snap
    }
    @discardableResult
    static func saveSnapshot(courses: [CourseDTO], config: SemesterConfig) -> ScheduleSnapshot {
        saveConfig(config)
        let snap = ScheduleSnapshot(updatedAt: .now, config: config, courses: courses)
        if let data = try? encoder.encode(snap) {
            try? FileManager.default.createDirectory(at: containerDirectoryURL, withIntermediateDirectories: true)
            try? data.write(to: snapshotURL, options: [.atomic])
        }
        return snap
    }
    static func encodeExportJSON(courses: [CourseDTO], config: SemesterConfig) -> String {
        guard let data = try? encoder.encode(ScheduleSnapshot(updatedAt: .now, config: config, courses: courses)),
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }
}
