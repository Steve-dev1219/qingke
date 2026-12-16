import Foundation
import Observation
import SwiftData
import WidgetKit

@Model
final class CourseRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var teacher: String
    var room: String
    var colorHex: String
    var weekday: Int
    var startPeriod: Int
    var endPeriod: Int
    var startWeek: Int
    var endWeek: Int
    var weekParityRaw: String
    var note: String
    var isSample: Bool
    var statusRaw: String = CourseStatus.enrolled.rawValue
    var customWeeksRaw: String = ""
    var createdAt: Date

    init(dto: CourseDTO) {
        id = dto.id; name = dto.name; teacher = dto.teacher; room = dto.room; colorHex = dto.colorHex
        weekday = dto.weekday; startPeriod = dto.startPeriod; endPeriod = dto.endPeriod
        startWeek = dto.startWeek; endWeek = dto.endWeek; weekParityRaw = dto.weekParity.rawValue
        note = dto.note; isSample = dto.isSample; statusRaw = dto.status.rawValue; createdAt = .now
        customWeeksRaw = dto.customWeeks?.map(String.init).joined(separator: ",") ?? ""
    }

    func apply(dto: CourseDTO) {
        name = dto.name; teacher = dto.teacher; room = dto.room; colorHex = dto.colorHex
        weekday = dto.weekday; startPeriod = dto.startPeriod; endPeriod = dto.endPeriod
        startWeek = dto.startWeek; endWeek = dto.endWeek; weekParityRaw = dto.weekParity.rawValue
        note = dto.note; isSample = dto.isSample; statusRaw = dto.status.rawValue
        customWeeksRaw = dto.customWeeks?.map(String.init).joined(separator: ",") ?? ""
    }

    func toDTO() -> CourseDTO {
        .init(id: id, name: name, teacher: teacher, room: room, colorHex: colorHex, weekday: weekday,
              startPeriod: startPeriod, endPeriod: endPeriod, startWeek: startWeek, endWeek: endWeek,
              weekParity: WeekParity(rawValue: weekParityRaw) ?? .all, note: note, isSample: isSample, status: CourseStatus(rawValue: statusRaw) ?? .enrolled,
              customWeeks: customWeeksRaw.isEmpty ? nil : customWeeksRaw.split(separator: ",").compactMap { Int($0) })
    }
}

enum AppTab: Hashable, Sendable { case today, week, importSchedule, settings }

@MainActor
@Observable
final class ScheduleStore {
    var config: SemesterConfig = SharedStore.loadConfig()
    var selectedTab: AppTab = .today
    var highlightedCourseID: UUID?
    var dataVersion = 0
    private(set) var courses: [CourseDTO] = []

    func seedSampleIfNeeded(in context: ModelContext) async {
        let count = (try? context.fetchCount(FetchDescriptor<CourseRecord>())) ?? 0
        if count == 0 && !SharedStore.hasSeededSample {
            for dto in SampleSchedule.sampleCourses { context.insert(CourseRecord(dto: dto)) }
            try? context.save(); SharedStore.hasSeededSample = true
        }
        await syncAll(from: context)
    }

    func syncAll(from context: ModelContext) async {
        let desc = FetchDescriptor<CourseRecord>(sortBy: [SortDescriptor(\.weekday), SortDescriptor(\.startPeriod)])
        let dtos = ((try? context.fetch(desc)) ?? []).map { $0.toDTO() }
        if dtos != courses { courses = dtos; dataVersion += 1 }
        SharedStore.saveSnapshot(courses: dtos, config: config)
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationManager.shared.reschedule(courses: dtos, config: config)
        LiveActivityManager.autoSync(courses: dtos, config: config)
    }

    func upsert(dto: CourseDTO, in context: ModelContext) async {
        let tid = dto.id
        if let hit = (try? context.fetch(FetchDescriptor<CourseRecord>(predicate: #Predicate { $0.id == tid })))?.first { hit.apply(dto: dto) }
        else { context.insert(CourseRecord(dto: dto)) }
        try? context.save(); await syncAll(from: context)
    }

    func delete(id: UUID, in context: ModelContext) async {
        let tid = id
        if let hit = (try? context.fetch(FetchDescriptor<CourseRecord>(predicate: #Predicate { $0.id == tid })))?.first {
            context.delete(hit); try? context.save(); await syncAll(from: context)
        }
    }

    func importCourses(_ dtos: [CourseDTO], clearExisting: Bool, in context: ModelContext) async {
        if clearExisting { for r in (try? context.fetch(FetchDescriptor<CourseRecord>())) ?? [] { context.delete(r) } }
        for var d in dtos { d.isSample = false; context.insert(CourseRecord(dto: d)) }
        SharedStore.hasSeededSample = true; try? context.save(); await syncAll(from: context)
    }

    func clearSampleCourses(in context: ModelContext) async {
        for r in (try? context.fetch(FetchDescriptor<CourseRecord>(predicate: #Predicate { $0.isSample }))) ?? [] { context.delete(r) }
        SharedStore.hasSeededSample = true; try? context.save(); await syncAll(from: context)
    }

    func clearAllCourses(in context: ModelContext) async {
        for r in (try? context.fetch(FetchDescriptor<CourseRecord>())) ?? [] { context.delete(r) }
        SharedStore.hasSeededSample = true; try? context.save(); await syncAll(from: context)
    }

    func restoreSampleCourses(in context: ModelContext) async {
        await clearSampleCourses(in: context)
        for d in SampleSchedule.sampleCourses { context.insert(CourseRecord(dto: d)) }
        try? context.save(); await syncAll(from: context)
    }

    func updateConfig(_ cfg: SemesterConfig, in context: ModelContext) async {
        var norm = cfg; norm.startDate = SemesterConfig.mondayOfWeek(containing: cfg.startDate)
        config = norm; await syncAll(from: context)
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "qingke" else { return }
        switch url.host?.lowercased() {
        case "today": selectedTab = .today
        case "week": selectedTab = .week
        case "import": selectedTab = .importSchedule
        case "settings": selectedTab = .settings
        case "course":
            selectedTab = .today
            if let s = url.pathComponents.dropFirst().first, let id = UUID(uuidString: s) { highlightedCourseID = id }
        default: break
        }
    }
}
